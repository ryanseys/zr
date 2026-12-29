# frozen_string_literal: true

require "test_helper"
require_relative "../../lib/zr/machine/host/boot"

# The heap's allocator and its sweep (lib/zr/runtime/kernel/heap.rb), on
# CRuby, against a model of the cells in use: an allocation takes the free
# cells of an arena in runs, the allocated map gets their bits when a run
# ends, and the sweep visits a dead cell only if it owns memory.
class HeapRunsTest < Minitest::Test
  # Cells of 256 bytes, of which the boot uses few.
  INDEX = 3

  def setup
    @boot = Zr::Machine::Host::Boot.new
    @k = @boot.kern
    @sc = @k.zr_size_class(INDEX)
    # The test does the marks of a collection itself.
    @k::Heap[@k.zr_heap].disabled = 1
    @random = Random.new(14)
  end

  def test_an_allocation_takes_each_free_cell_once_before_a_new_arena
    live = cells
    made = @k::SizeClass[@sc].allocated
    3.times do
      arenas = @k::SizeClass[@sc].arenas
      free = (arenas * @k::ARENA_CELLS) - live.size
      taken = Array.new(free) { take }
      made += free

      assert_equal free, taken.uniq.size
      assert_empty taken & live
      assert_equal arenas, @k::SizeClass[@sc].arenas
      live += taken

      assert_equal live.sort, cells
      assert_equal made, @k::SizeClass[@sc].allocated
      live = survivors(live)
      sweep(live)

      assert_equal live.sort, cells
      assert_equal (arenas * @k::ARENA_CELLS) - live.size, @k::SizeClass[@sc].freed
    end
  end

  # C's words are looked up between two allocations (zr_live_cell_p), when
  # the map does not have the last cells yet.
  def test_a_cell_is_live_from_its_allocation_on
    taken = Array.new(100) { take }

    assert(taken.all? { |cell| @k.zr_live_cell_p(cell) })
    refute @k.zr_live_cell_p(taken.last + 256)
    refute @k.zr_live_cell_p(taken.last + 8)
    @k.zr_runs_close

    assert(taken.all? { |cell| @k.zr_live_cell_p(cell) })
    refute @k.zr_live_cell_p(taken.last + 256)
  end

  # While the heap is slow, each allocation goes to zr_alloc_slow, and it
  # still loses no cell.
  def test_a_slow_heap_ends_each_run_and_goes_on_in_the_same_place
    first = take
    @k.zr_heap_slow
    slow = Array.new(5) do
      cell = take

      assert_equal @k::SizeClass[@sc].stop, @k::SizeClass[@sc].next
      @k.zr_heap_slow
      cell
    end
    @k.zr_heap_slow_update

    assert_equal 0, @k::Heap[@k.zr_heap].slow
    assert_equal (1..6).map { |i| first + (i * 256) }, [*slow, take]
  end

  # A dead cell with a malloc'd buffer gives it back, and its header is
  # poison. The sweep reads no other dead cell.
  def test_the_sweep_visits_the_dead_cells_that_own_memory
    long = @k.zr_str_new(@boot.host.bytes("x" * 1000), 1000)
    short = @k.zr_str_new(@boot.host.bytes("x" * 150), 150)
    grown = @k.zr_str_new(@boot.host.bytes("x" * 150), 150)
    kept = @k.zr_str_new(@boot.host.bytes("x" * 1000), 1000)
    @k.zr_str_grow(grown, 500)
    header = @k::RBasic[short].flags
    before = @k::Heap[@k.zr_heap].malloced
    owned = [long, grown].sum { |s| @k::RString[s].capa + 1 }
    # A String of 1,000 bytes has a cell of the smallest size for a String.
    @k::Heap[@k.zr_heap].verify = 1
    sweep(cells - [short, grown], dead: [long])

    assert_equal owned, before - @k::Heap[@k.zr_heap].malloced
    assert_equal [@k::POISON, @k::POISON, header], [long, grown, short].map { |s| @k::RBasic[s].flags }
    assert_equal [true, false, false, false], ([kept, long, grown, short].map { |s| @k.zr_live_cell_p(s) })
  end

  # What an error for lack of memory unwound is old garbage. No arena can be
  # made and a minor collection frees nothing, so a major one must run.
  def test_a_full_heap_frees_its_old_garbage_before_the_program_ends
    heap = @k::Heap[@k.zr_heap]
    refuse_memory
    free = (@k::SizeClass[@sc].arenas * @k::ARENA_CELLS) - cells.size
    free.times { take }
    heap.disabled = 0
    3.times { @k.zr_gc_for_memory }
    # The host pinned the result of each call.
    @boot.host.pins.pop(free)
    before = heap.majors

    assert take
    assert_equal before + 1, heap.majors
  end

  private

  # The system gives no arena, and nothing to keep back.
  def refuse_memory
    malloc = @k::Libc.method(:malloc)
    kept = @k::MEMORY_KEPT
    @k::Libc.define_singleton_method(:malloc) { |bytes| bytes == kept ? 0 : malloc.call(bytes) }
    @k::Libc.define_singleton_method(:posix_memalign) { |*| Errno::ENOMEM::Errno }
    @k.define_singleton_method(:zr_memory_exhausted) { raise "the program ended" }
  end

  def take = @k.zr_alloc_in(@k::T_FLOAT | @k::FL_ALLOCATED, @k::QNIL, INDEX)

  # The arenas of all sizes, or of the size under test.
  def arenas(index = nil)
    all = Array.new(@k::Heap[@k.zr_heap].arenas) { |i| @k.zr_arena_at(i) }
    index ? all.select { |a| @k::ArenaHead[a].index == index } : all
  end

  def map(at) = Zr::Machine::Host::Memory.read(at, @k::MARK_BYTES)

  # The addresses that the allocated maps give for the size under test.
  def cells
    @k.zr_runs_close
    arenas(INDEX).flat_map do |a|
      first = @k.zr_arena_first(a)
      bits = map(@k.zr_arena_allocated(a)).unpack1("b*") #: String
      bits.each_char.with_index.filter_map { |bit, i| first + (i * 256) if bit == "1" }
    end.sort
  end

  # Some of the cells: stretches of up to 200, and single ones.
  def survivors(live)
    live.sort.slice_when { |_, _| @random.rand(100).zero? }.flat_map do |stretch|
      case @random.rand(3)
      when 0 then stretch
      when 1 then stretch.select { @random.rand(4).zero? }
      else []
      end
    end
  end

  # What a collection does after its marks: `kept` lives on, and so do all
  # cells of the other sizes but `dead`.
  def sweep(kept, dead: [])
    @k.zr_runs_close
    @k.zr_heap_slow
    arenas.each { |a| Zr::Machine::Host::Memory.write(@k.zr_arena_marks(a), map(@k.zr_arena_allocated(a))) }
    arenas(INDEX).each { |a| Zr::Machine::Host::Memory.write(@k.zr_arena_marks(a), "\0" * @k::MARK_BYTES) }
    kept.each { |cell| @k.zr_mark_set(cell) }
    dead.each { |cell| @k.zr_mark_unset(cell) }
    @k.zr_sweep
    @k.zr_heap_slow_update
  end
end
