# frozen_string_literal: true

require "test_helper"
require_relative "../../lib/zr/backend/native/regalloc"
require_relative "../../lib/zr/backend/native/split"
require_relative "../../lib/zr/ir/verify"
require_relative "../support/ir_interp"

# What the backends do before they select instructions: how often a block
# runs (`IR::Frequency`), where a value is live (`Native::Ranges`), which
# word of the record holds it (`Native::Homes`), and how a value that lives
# across calls is split (`Native::Split`). `regalloc_differential_test.rb`
# runs random functions through all of it.
class NativeSplitTest < Minitest::Test
  Native = Zr::Backend::Native
  POOLS = Native::Pools.new(callee: %i[s0 s1 s2 s3], caller_saved: %i[t0 t1 t2 t3 t4 t5], args: %i[t0 t1], open_cost: 2.0)

  def function(name, params, ret)
    f = Zr::IR::Function.new(name, params, ret)
    yield f, *f.args
    f
  end

  def split(f, symbols: true)
    f.analysis.uses
    Native::Split.run(f, POOLS, Zr::IR::Frequency.new(f), short: ->(k) { k < 1 << 16 }, symbols: symbols)
    Zr::IR::Verify.check(f, strict: true)
  end

  def ops(block) = block.insts.map(&:op)

  # The registers, when the backend makes a constant and a slot's address at
  # each read.
  def registers(f)
    remade = f.blocks.flat_map(&:insts).select { |i| %i[iconst stack_addr].include?(i.op) }.to_set { |i| i.results[0] }
    Native::Regalloc.of(f, POOLS, Zr::IR::Frequency.new(f), types: Zr::IR::Types.of(f), skip: remade)
  end

  # `for i in 0...n; f(); end; return x`, with a slow path in the body.
  def loop_with_a_call(slow_only: false)
    function("looped", %w[i64 i64], "i64") do |f, n, x|
      g = f.callee("g", [], nil)
      head, (i,) = f.block(["i64"])
      body = f.label
      slow = f.cold(f.label)
      after = f.label
      done = f.label
      f.jump(head, [f.iconst("i64", 0)])
      f.switch(head)
      f.brif(f.icmp("slt", i, n), body, done)
      f.switch(body)
      f.call(g) unless slow_only
      f.brif(f.icmp("eq", i, x), slow, after)
      f.switch(slow)
      f.call(g)
      f.jump(after)
      f.switch(after)
      f.jump(head, [f.iadd(i, f.iconst("i64", 1))])
      f.switch(done)
      f.ret(x)
      @names = { head: head, body: body, slow: slow, after: after, done: done }
    end
  end

  def test_a_loop_runs_more_and_a_slow_path_less
    f = loop_with_a_call
    runs = Zr::IR::Frequency.new(f)

    assert_in_delta 1.0, runs.of(f.entry_block.name)
    assert_in_delta 8.0, runs.of(@names[:head])
    assert_operator runs.of(@names[:body]), :>, 4.0
    assert_operator runs.of(@names[:slow]), :<, 0.1
    assert_operator runs.of(@names[:done]), :<=, 1.0
    assert runs.cold?(@names[:slow])
    refute runs.cold?(@names[:after])
    assert_equal @names[:head], runs.loop_of(@names[:slow]).header
    assert_nil runs.loop_of(@names[:done])
  end

  def test_a_value_is_live_from_its_definition_to_its_last_read
    f = loop_with_a_call
    ranges = Native::Ranges.new(f, Zr::IR::Frequency.new(f))
    at = f.blocks.each_with_index.to_h { |b, n| [b.name, n] }
    x = ranges.numbers.fetch(f.args[1])
    live = ranges.pieces[x].each_slice(3).map(&:first)

    assert_equal at.values.sort, live.sort, "the return reads it after the loop"
    assert ranges.hot[x]
    assert ranges.cold[x]
    calls = [] #: Array[Zr::IR::Inst]
    ranges.across(x) { |i| calls << i }
    assert_equal 2, calls.size
  end

  def test_registers_are_free_in_the_gaps_of_a_value
    f = function("long", ["i64"], "i64") do |f, x|
      100.times { x = f.iadd(x, x) }
      f.ret(x)
    end
    grid = Native::Grid.new(f)
    words = grid.words
    Native::Grid.take(words, grid.cells([0, 3, 130]))

    refute Native::Grid.free?(words, grid.cells([0, 130, 131]))
    refute Native::Grid.free?(words, grid.cells([0, 0, 200]))
    refute Native::Grid.free?(words, grid.cells([0, 60, 60]))
    assert Native::Grid.free?(words, grid.cells([0, 0, 2]))
    assert Native::Grid.free?(words, grid.cells([0, 131, 200]))
    assert words.all? { |w| w < 1 << 60 }
  end

  # The counter of a loop and its next value are never live together.
  def test_values_that_a_move_connects_share_a_register
    f = function("counted", %w[i64 i64], "i64") do |f, n, x|
      head, (i, sum) = f.block(%w[i64 i64])
      body, done = f.label, f.label
      f.jump(head, [f.iconst("i64", 0), x])
      f.switch(head)
      f.brif(f.icmp("slt", i, n), body, done)
      f.switch(body)
      @moves = { i => f.iadd(i, f.iconst("i64", 1)), sum => f.iadd(sum, x) }
      f.jump(head, @moves.values)
      f.switch(done)
      f.ret(sum)
    end
    given = registers(f).registers

    @moves.each { |param, arg| assert_equal given.fetch(param), given.fetch(arg) }
    assert_equal 2, @moves.keys.map { |v| given.fetch(v) }.uniq.size
  end

  # Two values that change places are live together.
  def test_values_that_are_live_together_do_not_share_a_register
    f = function("swapped", %w[i64 i64 i64], "i64") do |f, n, x, y|
      head, (i, a, b) = f.block(%w[i64 i64 i64])
      body, done = f.label, f.label
      f.jump(head, [n, x, y])
      f.switch(head)
      f.brif(i, body, done)
      f.switch(body)
      f.jump(head, [f.isub(i, f.iconst("i64", 1)), b, a])
      f.switch(done)
      f.ret(f.isub(a, b))
      @live = [i, a, b]
    end
    given = registers(f).registers

    assert_equal 3, @live.map { |v| given.fetch(v) }.uniq.size
  end

  # Ten values are more than there are registers. The loop's values are one
  # group for the whole loop, and then no register is free for all of it.
  def test_a_group_without_a_register_comes_apart
    f = function("crowded", ["i64"], "i64") do |f, x|
      head, params = f.block(["i64"] * 10)
      body, done = f.label, f.label
      f.jump(head, [x] * 10)
      f.switch(head)
      f.brif(params[0], body, done)
      f.switch(body)
      next_ones = params.map { |v| f.iadd(v, x) }
      f.jump(head, next_ones)
      f.switch(done)
      f.ret(params.reduce { |a, b| f.iadd(a, b) })
      @values = params + next_ones
    end
    given = registers(f).registers

    size = POOLS.callee.size + POOLS.caller_saved.size

    assert_equal size, given.values.uniq.size
    assert_operator @values.count { |v| given.key?(v) }, :>, size
  end

  # A call's result that the function returns is already where it must be.
  def test_the_result_of_a_call_asks_for_the_register_of_a_result
    pools = Native::Pools.new(callee: %i[s0], caller_saved: %i[t0 t1 t2], args: %i[t0 t1], result: :t2, open_cost: 2.0)
    f = function("passed", ["i64"], "i64") do |f, x|
      @result = f.call_val(f.callee("g", ["i64"], "i64"), [x])
      f.ret(@result)
    end
    plan = Native::Regalloc.of(f, pools, Zr::IR::Frequency.new(f), types: Zr::IR::Types.of(f))

    assert_equal :t2, plan.registers.fetch(@result)
    assert_equal :t0, plan.registers.fetch(f.args[0])
  end

  # A value that is read one time after a call is not worth a callee-saved
  # register, and no word of a record holds it.
  def test_a_value_read_after_a_call_goes_through_the_stack
    f = function("once", ["i64"], "i64") do |f, x|
      r = f.call_val(f.callee("g", ["i64"], "i64"), [x])
      f.ret(f.iadd(r, x))
    end
    split(f)

    assert_equal %i[stack_addr store call load iadd return], ops(f.blocks[0])
    assert_empty registers(f).registers.values & POOLS.callee
  end

  def test_a_value_that_a_loop_reads_after_calls_keeps_a_register
    f = loop_with_a_call
    split(f)

    refute_includes ops(f.block_named(@names[:body])), :load
    plan = registers(f)
    assert_includes POOLS.callee, plan.registers.fetch(f.args[0])
  end

  # Only the slow path calls: the values stay in caller-saved registers, and
  # the slow path saves them.
  def test_a_call_on_a_slow_path_splits_nothing
    f = loop_with_a_call(slow_only: true)
    before = f.blocks.map { |b| ops(b) }
    split(f)

    assert_equal before, f.blocks.map { |b| ops(b) }
    plan = registers(f)
    call = f.block_named(@names[:slow]).insts[0]
    assert_includes plan.saves.fetch(call), f.args[0]
    assert_empty plan.registers.values & POOLS.callee
  end

  # The lowering stores the argument in the record before the call, so the
  # value is read from there, and needs no store of its own.
  def test_a_value_in_the_record_is_loaded_from_it
    f = function("recorded", ["i64"], "i64") do |f, x|
      slot = f.slot(32)
      f.record = Zr::IR::Record.new(slot: slot, values: 8, live: nil, sees: Zr::IR::Effects::FRAMES, shared: [], written: [], held: [],
                                    named: [], relinks: [], doubles: 0...0)
      rec = f.stack_addr(slot)
      f.store(rec, f.symbol_value(f.symbol("top")))
      f.store(x, rec, 8)
      r = f.call_val(f.callee("g", [], "i64"))
      f.ret(f.iadd(r, x))
    end
    split(f)
    loads = f.blocks[0].insts.select { |i| i.op == :load }

    assert_equal [8], loads.map(&:offset)
    assert_equal 1, f.slots.size
    assert_equal 2, ops(f.blocks[0]).count(:store)
  end

  # `Verify` in `split` refuses a double that comes back as an integer.
  def test_a_double_in_the_record_is_loaded_as_one
    f = function("recorded", ["f64"], "f64") do |f, x|
      slot = f.slot(32)
      f.record = Zr::IR::Record.new(slot: slot, values: 8, live: nil, sees: Zr::IR::Effects::FRAMES, shared: [], written: [], held: [],
                                    named: [], relinks: [], doubles: 24...32)
      rec = f.stack_addr(slot)
      f.store(rec, f.symbol_value(f.symbol("top")))
      f.store(x, rec, 24)
      r = f.call_val(f.callee("g", [], "f64"))
      f.ret(f.fbinop(:fadd, r, x))
    end
    split(f)
    loads = f.blocks[0].insts.select { |i| i.op == :load }

    assert_equal([["f64", 24]], loads.map { |i| [i.type, i.offset] })
  end

  # Each part between two calls makes the address and the wide constant
  # for itself, and they need no store.
  def test_an_address_and_a_wide_constant_are_made_again
    f = function("again", [], "i64") do |f|
      g = f.callee("g", %w[i64 i64], "i64")
      cell = f.symbol_value(f.symbol("cell"))
      wide = f.iconst("i64", 0x1234_5678_9ABC)
      a = f.call_val(g, [cell, wide])
      b = f.call_val(g, [f.fetch("i64", cell), wide])
      f.ret(f.iadd(a, b))
    end
    split(f)
    made = ops(f.blocks[0])

    assert_equal 2, made.count(:symbol_value)
    assert_equal 2, made.count(:iconst)
    assert_equal 1, made.count(:store), "only the first result goes through the stack"
  end

  def test_a_wide_function_gives_the_same_answer_after_the_split
    f = function("many", %w[i64 i64], "i64") do |f, a, b|
      g = f.callee("mix", %w[i64 i64], "i64")
      values = [a, b]
      12.times { |k| values << f.call_val(g, [values[-1], values[-2 - (k % 3 == 2 ? 1 : 0)]]) }
      f.ret(values.reduce { |x, y| f.iadd(x, f.bxor(y, a)) })
    end
    mix = function("mix", %w[i64 i64], "i64") { |f, x, y| f.ret(f.iadd(f.imul(x, f.iconst("i64", 31)), y)) }
    run = -> { Zr::IR::Interp.new([f, mix]).answer("many", [3, 4]) }
    before = run.call
    split(f)

    assert_equal before, run.call
  end
end
