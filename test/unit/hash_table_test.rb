# frozen_string_literal: true

require "test_helper"
require_relative "../support/kernel_values"

# The runtime's Hash (lib/zr/runtime/kernel/hash_table.rb and hash.rb) on
# CRuby, against ruby's own with the same random operations. After each one
# the table must have ruby's pairs in ruby's order, and a search must find
# each entry.
class HashTableTest < Minitest::Test
  include KernelValues

  TEXTS = ["", "a", "ab", "name", "a text of more than sixteen bytes", "é", "日本語", *(0..30).map { |i| "key#{i}" }].freeze
  SYMBOLS = %i[a b c name id value x y z key].freeze
  WORDS = [*0..12, *100..130, (2**61) - 1, -1, -(2**61), nil, true, false, 1.5, 2.0, -7.25, 0.0, *SYMBOLS].freeze
  # Each use of a key that is no word makes a new object: a Float of the heap,
  # or a String.
  KEYS = [*WORDS, -0.0, 1e300, 1e-320, *TEXTS].freeze
  # A Hash of the kernel beside ruby's.
  Pair = Struct.new(:ruby, :table)

  def setup
    @k = Zr::Session.current.memo(:hash_table_test) { Zr::Machine::Host::Boot.new }.kern
    @k::Heap[@k.zr_heap].disabled = 1
    @random = Random.new(23)
    @sites = {}
    @pool = Array.new(3) { Pair.new({}, @k.zr_hash_new) }
  end

  def test_random_operations_leave_ruby_s_pairs_in_ruby_s_order
    steps = %i[store store store store fetch fetch fetch delete delete twin clear shift literal replace update many walk rehash]
    800.times do
      pair = pick(@pool)
      step = pick(steps)
      send(step, pair)
      check(pair, step)
      @pool.delete_at(rand(@pool.size)) if @pool.size > 8
    end
  end

  # A Hash that compares by identity searches by the key's own word.
  def test_words_are_the_same_keys_by_identity
    pair = Pair.new({}.compare_by_identity, @k.zr_hash_new)
    @k.zr_hash_compare_by_identity(pair.table)
    300.times do
      key = pick(WORDS)
      if rand(3).zero?
        assert_equal pair.ruby.delete(key).inspect, object(@k.zr_hash_delete_m(pair.table, value(key))).inspect
      else
        n = rand(1000)
        pair.ruby[key] = n
        @k.zr_hash_store(pair.table, value(key), value(n))
      end
      check(pair, :identity)
    end
  end

  # A String key is a frozen copy, but for one that is frozen already.
  def test_a_string_key_is_copied_unless_it_is_frozen
    open, frozen = values("open", "frozen")
    @k.zr_obj_freeze(frozen, 0, 0, @k::QNIL, @k::QNIL)
    table = @k.zr_hash_new
    [open, frozen].each { |key| @k.zr_hash_store(table, key, @k::QTRUE) }
    first, second = [0, 1].map { |i| entry(table, i).key }

    refute_equal open, first
    refute_equal 0, @k::RBasic[first].flags & @k::FL_FREEZE
    assert_equal frozen, second
  end

  private

  def rand(...) = @random.rand(...)
  def pick(list) = list.sample(random: @random)
  def entry(table, i) = @k::HEntry[@k::RHash[table].entries + (i * @k::HEntry.size)]

  # --- the steps

  def store(pair)
    key = pick(KEYS)
    n = value(rand(1000))
    pair.ruby[key] = object(n)
    done = case [rand(2), key]
           in 0, Symbol then @k.zr_hash_aset_sym(pair.table, value(key), n, site(key, :store))
           in 0, String then @k.zr_hash_aset_text(pair.table, n, site(key, :store), copy(key), key.bytesize, 1)
           else @k.zr_hash_set(pair.table, value(key), n)
           end

    assert_equal n, done
  end

  def fetch(pair)
    key = pick(KEYS)
    found = case [rand(2), key]
            in 0, Symbol then @k.zr_hash_aref_sym(pair.table, value(key), site(key, :fetch))
            in 0, String then @k.zr_hash_aref_text(pair.table, site(key, :fetch), copy(key), key.bytesize, 1)
            else @k.zr_hash_get(pair.table, value(key))
            end

    assert_equal [pair.ruby[key], pair.ruby.key?(key)], [object(found), object(@k.zr_hash_set_lookup_m(pair.table, value(key)))], key.inspect
  end

  def delete(pair)
    key = rand(3).zero? ? pick(KEYS) : pair.ruby.keys.sample(random: @random)
    gone = object(@k.zr_hash_delete_m(pair.table, value(key)))

    assert_equal pair.ruby.delete(key).inspect, gone.inspect
  end

  def twin(pair) = @pool << Pair.new(pair.ruby.dup, @k.zr_hash_dup_m(pair.table))

  def shift(pair) = assert_equal(pair.ruby.shift.inspect, object(@k.zr_hash_shift(pair.table)).inspect)

  def clear(pair)
    pair.ruby.clear
    @k.zr_hash_clear(pair.table)
  end

  def rehash(pair)
    pair.ruby.rehash
    @k.zr_hash_rehash(pair.table)
  end

  def literal(_pair)
    pairs = Array.new(rand(12)) { [pick(KEYS), rand(1000)] }
    words = @k::Libc.malloc((pairs.size * 16) + 16)
    pairs.flatten(1).each_with_index { |x, i| @k::Machine.store64(words + (i * 8), 0, @k::Machine.word(value(x))) }
    @pool << Pair.new(pairs.to_h, @k.zr_hash_of(pairs.size, words))
  end

  def replace(pair)
    other = @pool.reject { |p| p.equal?(pair) }.sample(random: @random) or return
    pair.ruby.replace(other.ruby)
    @k.zr_hash_copy_from(pair.table, other.table)
  end

  def update(pair)
    other = pick(@pool)
    pair.ruby.update(other.ruby)
    @k.zr_hash_update(pair.table, other.table)
  end

  def many(pair)
    first = rand(1000)
    rand(200).times do |i|
      key = i.even? ? first + i : "text #{first + i}"
      pair.ruby[key] = i
      @k.zr_hash_store(pair.table, value(key), value(i))
    end
  end

  # Deletes in a walk, which keeps the entries at their places until it ends.
  def walk(pair)
    head = @k::RHash[pair.table]
    head.iter += 1
    step = rand(1..4)
    pair.ruby.keys.each_slice(step) do |key, *|
      pair.ruby.delete(key)
      @k.zr_hash_delete_m(pair.table, value(key))
    end
    head.iter -= 1
  end

  # What a place with a literal key keeps, one for each key and use.
  def site(key, use)
    @sites[[key, use]] ||= @k::Libc.malloc(@k::KeySite.size).tap { |at| Zr::Machine::Host::Memory.write(at, "\0" * @k::KeySite.size) }
  end

  # --- what must hold after each step

  def check(pair, step)
    head = @k::RHash[pair.table]
    rows = Array.new(head.len) { |i| entry(pair.table, i) }
    live = rows.reject { |row| row.key == @k::QUNDEF }

    assert_equal pair.ruby.to_a.inspect, live.map { |row| [object(row.key), object(row.value)] }.inspect, step
    assert_equal live.size, head.live, step
    assert_operator head.len, :<=, head.cap, step
    assert(rows.first(head.first).none? { |row| live.include?(row) }, step)
    assert(rows.all? { |row| row.key != @k::QUNDEF || row.value == @k::QNIL }, step)
    check_index(head, rows, step) if head.cap > @k::HASH_SMALL
  end

  # Each entry has one word in the index, which a search from the place of its
  # code reaches with no empty word before it.
  def check_index(head, rows, step)
    size = head.cap * 2
    index = MEMORY.read(head.entries + (head.cap * @k::HEntry.size), size * 4).unpack("L*").map { |word| word % size } #: Array[Integer]
    found = rows.each.with_index(1).map do |row, number|
      place = (0...size).find { |i| [0, number].include?(index.fetch((row.hash + i) % size)) } #: Integer
      index.fetch((row.hash + place) % size)
    end

    assert_equal (1..rows.size).to_a, index.reject(&:zero?).sort, step
    assert_equal (1..rows.size).to_a, found, step
  end
end
