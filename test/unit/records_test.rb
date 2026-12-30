# frozen_string_literal: true

require "test_helper"
require_relative "../support/record_programs"

# The passes that move values between a function's record and registers
# (`IR::Passes::Locals`, `IR::Passes::Records`), what they know about the
# record (`IR::RecordWords`), and the check of the result
# (`IR::Verify::RecordCheck`).
class RecordsTest < Minitest::Test
  E = Zr::IR::Effects
  I = Zr::IR::Inst
  # The word that leads to the frame before, a word that a call can write,
  # and the word that says which slots hold a Value.
  SERIAL = 8
  LIVE = 16
  HEADER = 24

  # A function with a record of `slots` slots after its header. `fields`
  # changes what the record says.
  def function(slots, params = ["i64"], **fields)
    f = Zr::IR::Function.new("f", params, "i64")
    slot = f.slot(HEADER + (8 * slots))
    f.record = Zr::IR::Record.new(slot: slot, values: HEADER, live: nil, sees: E::FRAMES, shared: [], written: [SERIAL], held: [],
                                  named: [], relinks: [], doubles: 0...0, **fields)
    yield f, f.stack_addr(slot), *f.args
    f
  end

  # The same with a record that is in its chain, as the lowering makes it:
  # the header, an empty word in each slot, and the link. The block answers
  # the function's value.
  def linked(slots, params = ["i64"], **fields)
    function(slots, params, live: LIVE, **fields) do |f, rec, *args|
      @f = f
      @rec = rec
      @top = f.symbol_addr(f.symbol("top"))
      @prev = f.fetch("i64", @top)
      @empty = f.iconst("i64", 4)
      f.store(@prev, rec)
      f.store(f.iconst("i64", 0), rec, SERIAL)
      f.store(f.iconst("i64", slots << 1), rec, LIVE)
      slots.times { |i| free(i) }
      f.store(rec, @top, region: :task, mark: I::LINK)
      leave(yield(f, *args))
    end
  end

  def leave(value)
    @f.store(@prev, @top, region: :task, mark: I::UNLINK)
    @f.ret(value)
  end

  def put(i, value, mark = I::ACCESS) = @f.store(value, @rec, HEADER + (8 * i), mark: mark)
  def free(i) = put(i, @empty, I::CLEAR)

  def ops(f) = f.blocks.flat_map { |b| b.insts.map(&:op) }

  # The offsets that the block loads from, in order.
  def loads(b) = b.insts.filter_map { |i| i.offset if i.op == :load }

  # What each call finds in the word at LIVE: the constants that the
  # function stores there, in order.
  def masks(f)
    constants = f.blocks.flat_map(&:insts).filter_map { |i| [i.results[0], i.args[0]] if i.op == :iconst }.to_h
    f.blocks.flat_map(&:insts).filter_map { |i| constants.fetch(i.args[0]) if i.op == :store && i.offset == LIVE }
  end

  def run_pass(f, pass)
    pass.run(f)
    Zr::IR::Verify.check(f, strict: true)
  end

  def locals(f) = run_pass(f, Zr::IR::Passes::Locals)
  def records(f) = run_pass(f, Zr::IR::Passes::Records)

  def sees(f) = f.call(f.callee("sees", [], nil, effects: E::ALL))

  def test_a_slot_keeps_its_value_across_a_call_that_sees_frames
    f = function(1) do |f, rec, arg|
      f.store(arg, rec, HEADER)
      sees(f)
      f.ret(f.fetch("i64", rec, HEADER))
    end
    run_locals_only(f)
    assert_equal %i[stack_addr store call return], ops(f), "the read is the argument, and the write stays"
    assert_equal f.args, f.blocks.last.insts.last.args
  end

  # A function with no header is no record for `RecordCheck`.
  def run_locals_only(f)
    Zr::IR::Passes::Locals.run(f)
    Zr::IR::Verify.check(f)
  end

  def test_a_call_with_the_address_of_a_slot_can_write_it_and_the_ones_after_it
    f = function(3) do |f, rec, arg|
      3.times { |i| f.store(arg, rec, HEADER + (8 * i)) }
      f.call(f.callee("take", ["i64"], nil, effects: 0), [f.iadd(rec, f.iconst("i64", HEADER + 8))])
      f.ret((0..2).map { |i| f.fetch("i64", rec, HEADER + (8 * i)) }.reduce { |a, b| f.iadd(a, b) })
    end
    locals(f)
    assert_equal [HEADER + 8, HEADER + 16], loads(f.blocks.last)
  end

  def test_a_loop_variable_becomes_a_parameter_of_its_head
    f = function(1) do |f, rec, arg|
      f.store(f.iconst("i64", 0), rec, HEADER)
      head, body, out = f.label, f.label, f.label
      f.jump(head)
      f.switch(head)
      f.brif(f.icmp("slt", f.fetch("i64", rec, HEADER), arg), body, out)
      f.switch(body)
      sees(f)
      f.store(f.iadd(f.fetch("i64", rec, HEADER), f.iconst("i64", 2)), rec, HEADER)
      f.jump(head)
      f.switch(out)
      f.ret(f.fetch("i64", rec, HEADER))
    end
    locals(f)
    refute_includes ops(f), :load
    assert_equal [1], f.blocks.map { |b| b.params.size }.drop(1).reject(&:zero?), "only the head takes it"
  end

  def test_a_shared_slot_and_a_word_that_a_call_writes_stay_in_memory
    f = function(2, shared: [HEADER...(HEADER + 8)]) do |f, rec, arg|
      f.store(arg, rec, SERIAL)
      f.store(arg, rec, HEADER)
      f.store(arg, rec, HEADER + 8)
      sees(f)
      f.ret([SERIAL, HEADER, HEADER + 8].map { |at| f.fetch("i64", rec, at) }.reduce { |a, b| f.iadd(a, b) })
    end
    run_locals_only(f)
    assert_equal [SERIAL, HEADER], loads(f.blocks.last)
  end

  def test_an_address_that_a_block_takes_leaves_the_record_alone
    f = function(1) do |f, rec, arg|
      f.store(arg, rec, HEADER)
      join, (at,) = f.block(["i64"])
      f.jump(join, [f.iadd(rec, f.iconst("i64", HEADER))])
      f.switch(join)
      f.store(f.iconst("i64", 7), at)
      f.ret(f.fetch("i64", rec, HEADER))
    end
    refute_predicate Zr::IR::RecordWords.new(f), :usable?
    before = ops(f)
    locals(f)
    assert_equal before, ops(f)
  end

  # Any code can use the slot then, a call that gets no address too.
  def test_an_address_of_a_slot_in_other_memory_leaves_the_record_alone
    keeps = lambda do |at, **fields|
      function(2, **fields) do |f, rec, arg|
        f.store(f.iadd(rec, f.iconst("i64", at)), arg)
        f.ret(arg)
      end
    end
    refute_predicate Zr::IR::RecordWords.new(keeps.(HEADER + 8)), :usable?
    assert_predicate Zr::IR::RecordWords.new(keeps.(HEADER, shared: [HEADER...(HEADER + 8)])), :usable?, "an Env has the shared slots"
    assert_predicate Zr::IR::RecordWords.new(keeps.(0)), :usable?, "a frame is known by the address of its record"
  end

  def test_a_function_whose_calls_do_not_see_frames_writes_no_record
    f = linked(3) do |f, arg|
      put(0, arg)
      put(1, f.call_val(f.callee("leaf", [], "i64", effects: E::REGIONS)))
      arg
    end
    records(f)
    refute_includes ops(f), :store
  end

  def test_only_the_path_with_the_call_writes_and_links_the_record
    f = linked(2) do |f, arg|
      put(0, arg)
      slow, done = f.cold(f.label), f.label
      f.brif(f.icmp("eq", arg, f.iconst("i64", 9)), slow, done)
      f.switch(slow)
      sees(f)
      f.jump(done)
      f.switch(done)
      arg
    end
    records(f)
    slow, fast = f.blocks.partition(&:cold)
    refute_includes fast.flat_map { |b| b.insts.map(&:op) }, :store
    stores = slow.flat_map(&:insts).select { |i| i.op == :store }
    assert_equal [SERIAL, HEADER, 0, 0, LIVE, 0], stores.map(&:offset), "the record, its link, the slots in use, and the end of the link"
    assert_equal [I::LINK, I::UNLINK], stores.map(&:flags) - [I::ACCESS]
  end

  # Each iteration makes a new value for the slot, and the value goes around
  # both loops in a register. Only the way with the call stores it.
  def test_a_value_that_goes_around_two_loops_is_stored_for_a_call_only
    f = linked(1) do |f, arg|
      put(0, arg)
      outer, inner, slow, rest, last, out = Array.new(6) { f.label }
      f.jump(outer)
      f.switch(outer)
      f.jump(inner)
      f.switch(inner)
      value = f.fetch("i64", @rec, HEADER)
      f.brif(f.icmp("eq", value, f.iconst("i64", 24)), f.cold(slow), rest)
      f.switch(slow)
      sees(f)
      f.jump(rest)
      f.switch(rest)
      put(0, f.iadd(value, f.iconst("i64", 8)))
      f.brif(f.band(value, f.iconst("i64", 16)), inner, last)
      f.switch(last)
      f.brif(f.band(value, f.iconst("i64", 64)), outer, out)
      f.switch(out)
      f.fetch("i64", @rec, HEADER)
    end
    locals(f)
    records(f)
    slow, fast = f.blocks.partition(&:cold).map { |blocks| blocks.flat_map(&:insts).count { |i| i.op == :store && i.offset == HEADER } }

    assert_equal [1, 0], [slow, fast]
  end

  def test_the_mask_names_the_slots_that_hold_a_cell
    f = linked(5) do |f, arg|
      put(0, arg)
      put(1, f.iconst("i64", 7))
      put(2, f.call_val(f.callee("leaf", [], "i64", effects: E::REGIONS)))
      put(3, f.iadd(arg, f.iconst("i64", 2)), I::PLAIN)
      put(4, arg)
      sees(f)
      free(2)
      sees(f)
      sees(f)
      arg
    end
    records(f)
    assert_equal [0b1011, 0b11], masks(f), "no constant, no number, and one slot for the cell that two slots have"
  end

  def test_a_word_of_the_header_keeps_a_cell_alive_too
    f = linked(2, held: [SERIAL], written: []) do |f, arg|
      f.store(arg, @rec, SERIAL)
      put(1, arg)
      sees(f)
      arg
    end
    records(f)
    assert_equal [1], masks(f)
  end

  def test_the_mask_has_each_named_slot_that_is_not_empty
    f = linked(4, named: [HEADER...(HEADER + 32)]) do |f, arg|
      put(0, arg)
      put(1, arg)
      put(2, f.iconst("i64", 7))
      put(3, @empty)
      sees(f)
      arg
    end
    records(f)
    assert_equal [0b1111], masks(f)
  end

  def test_a_record_with_more_slots_than_a_mask_has_bits_keeps_the_count
    [62, 63].each do |slots|
      f = linked(slots) do |f, arg|
        put(slots - 1, arg)
        sees(f)
        arg
      end
      records(f)
      assert_equal [slots == 62 ? (1 << 62) | 1 : 63 << 1], masks(f)
    end
  end

  def test_a_call_with_the_address_of_slots_reads_the_ones_in_use
    f = linked(4) do |f, arg|
      put(1, f.iconst("i64", 7))
      put(2, arg)
      f.call(f.callee("take", ["i64"], nil, effects: 0), [f.iadd(@rec, f.iconst("i64", HEADER + 8))])
      f.iadd(f.fetch("i64", @rec, HEADER + 8), f.fetch("i64", @rec, HEADER))
    end
    records(f)
    assert_equal [HEADER, HEADER + 8, HEADER + 16], stored_slots(f), "slot 0 is read below, and slot 3 is free"
  end

  def stored_slots(f)
    f.blocks.flat_map(&:insts).filter_map { |i| i.offset if i.op == :store && i.offset >= HEADER }.sort
  end

  def test_a_path_with_the_record_unlinks_it_before_it_meets_one_without
    f = linked(1) do |f, arg|
      yes, no, done = f.cold(f.label), f.label, f.label
      f.brif(arg, yes, no)
      f.switch(yes)
      sees(f)
      f.jump(done)
      f.switch(no)
      f.jump(done)
      f.switch(done)
      f.brif(f.icmp("eq", arg, f.iconst("i64", 3)), (last = f.cold(f.label)), (out = f.label))
      f.switch(last)
      sees(f)
      f.jump(out)
      f.switch(out)
      arg
    end
    records(f)
    marks = f.blocks.flat_map(&:insts).filter_map { |i| i.flags if [I::LINK, I::UNLINK].include?(i.flags) }
    assert_equal({ I::LINK => 2, I::UNLINK => 2 }, marks.tally)
    refute_includes f.blocks.last.insts.map(&:flags), I::UNLINK, "the return finds the frame before it at the top"
  end

  def test_the_check_finds_a_word_that_has_no_value_on_some_way
    f = linked(2) do |f, arg|
      sees(f)
      arg
    end
    f.blocks[0].insts.reject! { |i| i.op == :store && i.offset == SERIAL }
    assert_match(/call fn0 reads the word at 8 of the record/, refused(f))
    f = linked(2) do |f, arg|
      f.store(f.iconst("i64", 0b11), @rec, LIVE)
      sees(f)
      arg
    end
    f.blocks[0].insts.reject! { |i| i.op == :store && i.offset == HEADER }
    assert_match(/reads the word at #{HEADER} of the record/o, refused(f))
  end

  def test_the_check_finds_a_record_that_stays_linked
    f = linked(1) do |f, arg|
      sees(f)
      arg
    end
    f.blocks[0].insts.reject! { |i| i.flags == I::UNLINK }
    assert_match(/returns with its record in the chain/, refused(f))
  end

  def test_the_check_finds_a_call_with_no_constant_for_its_slots
    f = linked(1) do |f, arg|
      f.store(arg, @rec, LIVE)
      sees(f)
      arg
    end
    assert_match(/the slots in use are not known/, refused(f))
  end

  def refused(f)
    f.changed!(:insts)
    assert_raises(Zr::IR::Verify::Error) { Zr::IR::Verify.check(f, strict: true) }.message
  end

  ARGS = [[0, 0], [1, 5], [7, 2], [3, (1 << 64) - 1]].freeze
  # The passes that the random programs run through, with the share of the
  # programs that each one changes.
  PIPELINES = {
    "Locals" => ->(f) { Zr::IR::Passes::Locals.run(f) },
    "Records" => ->(f) { Zr::IR::Passes::Records.run(f) },
    "Locals and Records" => ->(f) { Zr::IR::Passes::Records.run(Zr::IR::Passes::Locals.run(f)) },
    "all passes" => ->(f) { Zr::IR::Passes.run(f) }
  }.freeze

  def test_the_bits_of_a_mask_longer_than_a_word
    numbers = [0, 1, 61, 62, 63, 123, 124, 300]

    assert_equal numbers, Zr::IR::Variables.bits(numbers.sum { |n| 1 << n })
  end

  # Each program returns the same value, and other code sees the same
  # records, before and after each pass and the whole pipeline.
  PIPELINES.each_with_index do |(name, pass), n|
    define_method(:"test_random_programs_keep_their_answers_after_#{name.tr(" ", "_")}") do
      fewer = 0
      seeds = ((n * 100)...((n + 1) * 100))
      seeds.each do |seed|
        expected = answers(Zr::Test::RecordPrograms.new(seed).functions)
        functions = Zr::Test::RecordPrograms.new(seed).functions
        Zr::IR::Verify.check(functions[0], strict: true)
        before = accesses(functions[0])
        pass.call(functions[0])
        Zr::IR::Verify.check(functions[0], strict: true)
        fewer += 1 if accesses(functions[0]) < before
        assert_equal expected, answers(functions), "seed #{seed}, #{name}"
      end
      assert_operator fewer, :>, seeds.size * 9 / 10, "most programs have an access that goes"
    end
  end

  def accesses(f) = ops(f).count { |op| %i[load store].include?(op) }

  def answers(functions) = ARGS.map { |args| Zr::Test::RecordPrograms.answer(functions, args) }
end
