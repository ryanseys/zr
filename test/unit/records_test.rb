# frozen_string_literal: true

require "test_helper"
require_relative "../support/record_programs"

# The passes that move values between a function's record and registers
# (`IR::Passes::Locals`), and what they know about the record
# (`IR::RecordWords`).
class RecordsTest < Minitest::Test
  E = Zr::IR::Effects
  HEADER = 16

  # A function with a record of `slots` slots after a two-word header.
  def function(slots, params = ["i64"], shared: [])
    f = Zr::IR::Function.new("f", params, "i64")
    slot = f.slot(HEADER + (8 * slots))
    f.record = Zr::IR::Record.new(slot: slot, values: HEADER, sees: E::FRAMES, shared: shared, written: [8])
    yield f, f.stack_addr(slot), *f.args
    f
  end

  def ops(f) = f.blocks.flat_map { |b| b.insts.map(&:op) }

  # The offsets that the block loads from, in order.
  def loads(b) = b.insts.filter_map { |i| i.offset if i.op == :load }

  def locals(f)
    Zr::IR::Passes::Locals.run(f)
    Zr::IR::Verify.check(f, strict: true)
  end

  def sees(f) = f.call(f.callee("sees", [], nil, effects: E::ALL))

  def test_a_slot_keeps_its_value_across_a_call_that_sees_frames
    f = function(1) do |f, rec, arg|
      f.store(arg, rec, HEADER)
      sees(f)
      f.ret(f.fetch("i64", rec, HEADER))
    end
    locals(f)
    assert_equal %i[stack_addr store call return], ops(f), "the read is the argument, and the write stays"
    assert_equal f.args, f.blocks.last.insts.last.args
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
      f.store(arg, rec, 8)
      f.store(arg, rec, HEADER)
      f.store(arg, rec, HEADER + 8)
      sees(f)
      f.ret([8, HEADER, HEADER + 8].map { |at| f.fetch("i64", rec, at) }.reduce { |a, b| f.iadd(a, b) })
    end
    locals(f)
    assert_equal [8, HEADER], loads(f.blocks.last)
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

  ARGS = [[0, 0], [1, 5], [7, 2], [3, (1 << 64) - 1]].freeze

  # Each program returns the same value, and other code sees the same
  # records, before and after each pass and the whole pipeline.
  def test_random_programs_keep_their_answers
    changed = 0
    300.times do |seed|
      expected = answers(Zr::Test::RecordPrograms.new(seed).functions)
      [->(f) { Zr::IR::Passes::Locals.run(f) }, ->(f) { Zr::IR::Passes.run(f) }].each_with_index do |pass, n|
        functions = Zr::Test::RecordPrograms.new(seed).functions
        before = ops(functions[0]).count(:load)
        pass.call(functions[0])
        Zr::IR::Verify.check(functions[0], strict: true)
        changed += 1 if ops(functions[0]).count(:load) < before
        assert_equal expected, answers(functions), "seed #{seed}, #{n.zero? ? "Locals" : "all passes"}"
      end
    end
    assert_operator changed, :>, 500, "most programs have a read that goes"
  end

  def answers(functions) = ARGS.map { |args| Zr::Test::RecordPrograms.answer(functions, args) }
end
