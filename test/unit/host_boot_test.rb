# frozen_string_literal: true

require "test_helper"
require_relative "../../lib/zr/machine/host/boot"

# The whole kernel booted on CRuby (`Machine::Host::Boot`): the heap,
# the core classes, and a collection that keeps each Value a host def
# holds.
class HostBootTest < Minitest::Test
  def self.boot = @boot ||= Zr::Machine::Host::Boot.new

  def setup
    @boot = self.class.boot
    @k = @boot.kern
    @host = @boot.host
  end

  def string(text)
    @k.zr_str_new(@host.bytes(text), text.bytesize)
  end

  def text(s) = Zr::Machine::Host::Memory.read(@k::RString[s].ptr, @k::RString[s].len)

  # zr_cframe_call saves its context after a C frame record's fields.
  def test_a_c_frame_record_has_the_size_that_the_stub_steps_over
    require_relative "../../lib/zr/backend/aarch64/stub"
    assert_equal Zr::Backend::Aarch64::Stub::CFRAME_CONTEXT, @k::CFrame.size
    assert_equal @k::CFrame.size + @k::CONTEXT_BYTES, @k::CFRAME_BYTES
  end

  # The walker's binders read the task's keyword word as the kernel
  # writes it: a word above KW_LENT is a table, any other is a Hash.
  def test_the_walker_knows_the_kernel_s_keyword_words
    require_relative "../../lib/zr/machine/host/walk"
    arguments = Zr::Machine::Host::Walk::Arguments
    assert_equal @k::KW_MUT, arguments::KW_MUT
    assert_equal @k::KW_LENT, arguments::KW_LENT
  end

  # A C call in a C frame record gives C's result, and leaves no record
  # linked in the task.
  def test_a_c_call_returns_what_c_returns
    labs = Fiddle::Handle::DEFAULT["labs"]
    argv = Zr::Machine::Host::Memory.zeroed(64)
    Zr::Machine::Host::Memory.write(argv, [-42].pack("q<"))

    assert_equal 42, @k.zr_call_c(labs, argv, 1)
    assert_equal 0, @k::Task[@k.zr_task].cframe
  end

  def test_the_boot_makes_the_core_classes
    object = @k.zr_global(@k::G_OBJECT)

    assert_equal @k.zr_global(@k::G_NUMERIC), @k::RClass[@k.zr_global(@k::G_INTEGER)].superclass
    assert_equal "Object", text(@k.zr_class_path(object))
  end

  def test_a_hash_and_an_array_hold_their_values
    hash = @host.pin(@k.zr_hash_new)
    50.times { |i| @k.zr_hash_store(hash, @k.zr_fix(i), string("v#{i}")) }

    assert_equal "v7", text(@k.zr_hash_lookup(hash, @k.zr_fix(7)))
  end

  # Under stress each allocation collects, and a freed cell is poisoned.
  # A Value that a host def held and did not pin would be freed.
  def test_a_collection_at_each_allocation_keeps_every_held_value
    @k.zr_gc_set_stress(@k::QTRUE)
    ary = @host.pin(@k.zr_ary_new(0))
    before = @k::Heap[@k.zr_heap].collections
    100.times do |i|
      s = string("left #{i} ")
      @k.zr_str_cat_bytes(s, string("right"))
      @k.zr_ary_push(ary, s)
    end

    assert_operator @k::Heap[@k.zr_heap].collections - before, :>=, 100
    entries = (0...100).map { |i| text(@k::Machine.load64(@k::RArray[ary].ptr, i * 8)) }

    assert_equal (0...100).map { |i| "left #{i} right" }, entries
  ensure
    @k.zr_gc_set_stress(@k::QFALSE)
  end

  # The record of a walked frame tells the collector which slots hold its
  # locals, so they live as long as the frame.
  def test_a_collection_keeps_the_locals_of_a_walked_frame
    require_relative "../../lib/zr/machine/host/walk"
    walk = Zr::Machine::Host::Walk.new(@boot)
    source = "def rows\n  a = [1]\n  b = [2]\n  [a, b]\nend\nrows\n"
    hir = Zr::Hir.build(source, "rows.rb", Zr::BuildOptions.new(target: Zr::Target.default), program: false)
    @k.zr_gc_set_stress(@k::QTRUE)
    rows = walk.send(:toplevel, hir, Zr::Machine::Host::Walk::Unit.new("rows.rb", false, hir.units, hir.node_ids), @k::KIND_TOP)

    assert_equal [1, 2], (0..1).map { |i| @k.zr_fix2long(@k.zr_ary_at(@k.zr_ary_at(rows, i), 0)) }
  ensure
    @k.zr_gc_set_stress(@k::QFALSE)
  end
end
