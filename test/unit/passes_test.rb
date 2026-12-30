# frozen_string_literal: true

require "test_helper"
require_relative "../../lib/zr/ir/passes"
require_relative "../support/ir_interp"

# The IR passes, one shape for each test: what a pass does to a function,
# and that the interpreter returns the same result before and after it.
class PassesTest < Minitest::Test
  def function(name, params, ret)
    f = Zr::IR::Function.new(name, params, ret)
    yield f, *f.args
    f
  end

  def ops(f) = f.blocks.flat_map { |b| b.insts.map(&:op) }

  def answer(f, args)
    Zr::IR::Interp.new([f]).answer(f.name, args)
  end

  # A lowering can drop a sequence when a constant operand already decides
  # it (for example, the collector's write barrier, where a literal
  # decides the whole test). It gets the constant of a value from the
  # function, which made its own constants. For any other value the
  # function returns nil, and the caller then emits the full sequence.
  def test_a_function_says_which_of_its_values_are_constants
    f = function("constants", ["i64"], "i64") do |f, arg|
      eight = f.iconst("i64", 8)
      assert_equal 8, f.iconst_of(eight)
      assert_equal 8, f.iconst_of(f.iconst("i64", 8)), "the same constant is the same value"
      assert_equal 0, f.iconst_of(f.iconst("i64", 0)), "zero is a constant, not an absence"
      assert_nil f.iconst_of(arg), "a parameter holds no constant"
      assert_nil f.iconst_of(f.iadd(arg, eight)), "nor does a value computed from one"
      f.ret(f.iadd(arg, eight))
    end
    assert_equal 42, answer(f, [34])
  end

  # A Hash copies and interns each String key that is not frozen, so the
  # names of values and blocks are interned, also when the lowering cache
  # loads a function.
  def test_names_are_interned_when_made_and_when_loaded
    f = function("names", ["i64"], "i64") { |f, arg| f.ret(f.iadd(arg, f.iconst("i64", 1))) }
    names = f.blocks.flat_map { |b| [b.name, *b.params.map(&:first), *b.insts.flat_map(&:results)] }
    assert names.all?(&:frozen?), "a new name is frozen"

    copy = Marshal.load(Marshal.dump(f), Zr::IR::INTERNED)
    loaded = copy.blocks.flat_map { |b| [b.name, *b.params.map(&:first), *b.insts.flat_map(&:results)] }
    assert_equal names, loaded
    assert loaded.zip(names).all? { |a, b| a.equal?(b) }, "a loaded name is the one interned String"
    refute_predicate Marshal.load(Marshal.dump("\x00\x01".b), Zr::IR::INTERNED), :frozen?, "bytes stay as they are"
  end

  def test_constants_fold_through_the_integer_operations
    f = function("fold", [], "i64") do |f|
      a = f.iadd(f.iconst("i64", 40), f.iconst("i64", 2))
      b = f.sdiv(f.iconst("i64", -7), f.iconst("i64", 2))
      c = f.ishl(f.iconst("i32", 1), f.iconst("i32", 33))
      f.ret(f.iadd(a, f.iadd(b, f.uextend("i64", c))))
    end
    was = answer(f, [])
    Zr::IR::Passes.prepare(f, strict: true)
    assert_equal %i[iconst return], ops(f)
    assert_equal was, answer(f, [])
    assert_equal (42 - 3 + 2) & 0xFFFF_FFFF_FFFF_FFFF, was
  end

  # Bit operations on constants fold to the value that the interpreter
  # returns, at the width of the constant: the zero count of zero is the width.
  def test_the_bit_tricks_fold_over_constants
    f = function("bits", [], "i64") do |f|
      ctz = f.bitop(:ctz, f.iconst("i64", 0x50))
      none = f.bitop(:clz, f.iconst("i32", 0))
      count = f.bitop(:popcnt, f.iconst("i64", 0xF0F0_0000_0000_0001))
      turned = f.bitop(:bswap, f.iconst("i32", 0x0102_0304))
      f.ret(f.iadd(f.iadd(ctz, f.uextend("i64", none)), f.iadd(count, f.uextend("i64", turned))))
    end
    was = answer(f, [])
    Zr::IR::Passes.prepare(f, strict: true)
    assert_equal %i[iconst return], ops(f)
    assert_equal was, answer(f, [])
    assert_equal 4 + 32 + 9 + 0x0403_0201, was
  end
  # `(x >> 3) | (x << 61)` is one rotation, in either order. Shifts that do
  # not move 64 bits together stay.
  def test_two_shifts_become_a_rotation
    f = function("rotate", %w[i64], "i64") do |f, x|
      right, left = [[:ushr, 3], [:ishl, 61]].map { |op, n| f.binop(op, x, f.iconst("i64", n)) }
      f.ret(f.iadd(f.iadd(f.bor(right, left), f.bor(left, right)), f.bor(right, f.ishl(x, f.iconst("i64", 60)))))
    end
    was = answer(f, [0x1234_5678_9ABC_DEF5])
    Zr::IR::Passes.prepare(f, strict: true)

    assert_equal %i[bor ishl rotr ushr], ops(f).select { |op| Zr::IR::Inst::BINOPS.include?(op) && op != :iadd }.uniq.sort
    assert_equal was, answer(f, [0x1234_5678_9ABC_DEF5])
  end

  # Unsigned `x * 8`, `x / 8` and `x % 8` become a shift, a shift and a
  # mask. A signed division does not, and a multiply by 6 stays a multiply.
  def test_power_of_two_mul_div_rem_become_shift_or_mask
    f = function("reduce", %w[i64], "i64") do |f, x|
      a = f.imul(x, f.iconst("i64", 8))
      b = f.udiv(x, f.iconst("i64", 8))
      c = f.urem(x, f.iconst("i64", 8))
      d = f.sdiv(x, f.iconst("i64", 8))
      e = f.imul(x, f.iconst("i64", 6))
      f.ret(f.iadd(f.iadd(f.iadd(a, b), f.iadd(c, d)), e))
    end
    was = answer(f, [1_000_003])
    Zr::IR::Passes.prepare(f, strict: true)

    assert_equal %i[ishl ushr band sdiv imul], ops(f).select { |op| Zr::IR::Inst::BINOPS.include?(op) && op != :iadd }
    assert_equal was, answer(f, [1_000_003])
    assert_equal 1_000_003 * 8 + 125_000 + 3 + 125_000 + 1_000_003 * 6, was
  end

  def test_identity_folds_to_operand_and_constant_branch_to_jump
    f = function("identity", %w[i64], "i64") do |f, x|
      y = f.iadd(x, f.iconst("i64", 0))
      z = f.imul(f.iconst("i64", 1), y)
      yes = f.label
      no = f.label
      f.brif(f.icmp("eq", f.iconst("i64", 3), f.iconst("i64", 3)), yes, no)
      f.switch(yes)
      f.ret(z)
      f.switch(no)
      f.ret(f.iconst("i64", 0))
    end
    Zr::IR::Passes.prepare(f, strict: true)
    assert_equal %i[return], ops(f)
    assert_equal ["v0"], f.entry_block.insts.first.args
    assert_equal 9, answer(f, [9])
  end

  def test_block_parameter_with_same_constant_on_all_edges_folds
    f = function("joined", %w[i64], "i64") do |f, p|
      yes = f.label
      no = f.label
      join, (size,) = f.block(["i64"])
      f.brif(f.icmp("eq", p, f.iconst("i64", 0)), yes, no)
      f.switch(yes)
      f.jump(join, [f.iconst("i64", 24)])
      f.switch(no)
      f.jump(join, [f.iconst("i64", 24)])
      f.switch(join)
      small = f.label
      large = f.label
      f.brif(f.icmp("sle", size, f.iconst("i64", 32)), small, large)
      f.switch(small)
      f.ret(f.iadd(p, f.iconst("i64", 1)))
      f.switch(large)
      f.ret(f.iconst("i64", 0))
    end
    Zr::IR::Passes.prepare(f, strict: true)
    assert_equal 1, ops(f).count(:icmp), "only the entry's own test is left"
    assert_equal [1, 8], [answer(f, [0]), answer(f, [7])]
  end

  def test_a_loop_head_is_not_taken_for_a_constant
    f = function("loop", %w[i64], "i64") do |f, n|
      head, (i,) = f.block(["i64"])
      body = f.label
      done = f.label
      f.jump(head, [f.iconst("i64", 0)])
      f.switch(head)
      f.brif(f.icmp("slt", i, n), body, done)
      f.switch(body)
      f.jump(head, [f.iadd(i, f.iconst("i64", 1))])
      f.switch(done)
      f.ret(i)
    end
    Zr::IR::Passes.prepare(f, strict: true)
    assert_equal [5, 0], [answer(f, [5]), answer(f, [-3])]
  end

  def test_dead_code_goes_and_a_store_stays
    f = function("dead", %w[i64], nil) do |f, p|
      f.iconst("i64", 5)
      f.iadd(f.iconst("i64", 1), p)
      f.store(f.iconst("i64", 8), p)
      f.ret
    end
    Zr::IR::Passes.prepare(f, strict: true)
    assert_equal %i[iconst store return], ops(f)
  end

  # `keep` is read, and nothing reads `drop`. The value that only `drop` gets
  # goes too, and the kept use counts agree with the function (the strict
  # check).
  def test_a_block_parameter_that_nothing_reads_goes_with_its_arguments
    f = function("params", ["i64"], "i64") do |f, n|
      one = f.iconst("i64", 1)
      head, (keep,) = f.block(%w[i64 i64])
      body = f.label
      done = f.label
      f.jump(head, [f.iconst("i64", 0), n])
      f.switch(head)
      f.brif(f.icmp("slt", keep, n), body, done)
      f.switch(body)
      f.jump(head, [f.iadd(keep, one), f.imul(keep, n)])
      f.switch(done)
      f.ret(keep)
    end
    f.analysis.uses
    before = answer(f, [5])
    Zr::IR::Passes::DCE.run(f)

    assert_equal [1, 1], f.blocks.map { |b| b.params.size }.reject(&:zero?), "the entry and the loop"
    refute_includes ops(f), :imul
    Zr::IR::Verify.check(f, strict: true)
    assert_equal before, answer(f, [5])
  end

  # A field of a struct in a struct: both sums go into the offsets.
  def test_a_load_and_a_store_take_the_constant_of_their_address
    f = function("fields", ["i64"], "i64") do |f, at|
      inner = f.iadd(at, f.iconst("i64", 16))
      f.store(f.iconst("i64", 9), f.iadd(inner, f.iconst("i64", 8)), 8)
      far = f.iadd(at, f.iconst("i64", 1 << 20))
      f.ret(f.iadd(f.fetch("i64", inner, 0), f.fetch("i64", far, 0)))
    end
    Zr::IR::Passes::Fold.run(f)
    at = f.args[0]
    accesses = f.blocks[0].insts.select { |i| %i[load store].include?(i.op) }

    assert_equal [[at, 32], [at, 16]], accesses.first(2).map { |i| [i.args.last, i.offset] }
    refute_equal at, accesses[2].args[0], "no target encodes this offset"
  end

  # `x | 1` has its lowest bit set, so a test of that bit has one answer.
  def test_a_known_bit_decides_a_test
    f = function("tagged", ["i64"], "i64") do |f, x|
      tagged = f.bor(f.ishl(x, f.iconst("i64", 1)), f.iconst("i64", 1))
      small = f.icmp("ne", f.band(tagged, f.iconst("i64", 1)), f.iconst("i64", 0))
      f.ret(f.csel(small, tagged, f.iconst("i64", 0)))
    end
    Zr::IR::Passes::Fold.run(f)
    Zr::IR::Passes::DCE.run(f)

    assert_equal %i[iconst ishl bor return], ops(f)
    assert_equal 11, answer(f, [5])
  end

  # Blocks that only jump, one after the other and in a circle.
  def test_an_edge_skips_every_block_that_only_jumps
    f = function("onward", ["i64"], "i64") do |f, x|
      steps = Array.new(4) { f.label }
      out, (r,) = f.block(["i64"])
      spin = f.label
      f.brif(x, steps[0], spin)
      steps.each_with_index do |l, k|
        f.switch(l)
        k == 3 ? f.jump(out, [x]) : f.jump(steps[k + 1])
      end
      f.switch(spin)
      f.jump(spin)
      f.switch(out)
      f.ret(r)
    end
    f.analysis.uses
    Zr::IR::Passes::Blocks.run(f)

    assert_equal [%i[brif], %i[return], %i[jump]], f.blocks.map { |b| b.insts.map(&:op) }.sort_by { |o| %i[brif return jump].index(o[0]) }
    Zr::IR::Verify.check(f, strict: true)
    assert_equal 3, answer(f, [3])
  end

  def test_a_load_reads_what_the_last_store_to_its_slot_put
    f = function("forward", %w[i64 i64], "i64") do |f, x, y|
      rec = f.stack_addr(f.slot(32))
      f.store(x, rec, 8)
      f.store(y, rec, 16)
      a = f.fetch("i64", f.iadd(rec, f.iconst("i64", 8)))
      f.call(f.callee("other", [], nil), [])
      b = f.fetch("i64", rec, 16)
      f.store(f.iconst("i8", 1), rec, 9)
      c = f.fetch("i64", rec, 8)
      f.ret(f.iadd(a, f.iadd(b, c)))
    end
    Zr::IR::Passes.prepare(f, strict: true)
    loads = f.entry_block.insts.select { |i| i.op == :load }
    assert_equal [16, 8], loads.map(&:offset)
    assert_equal 3, f.entry_block.insts.count { |i| i.op == :store }
  end

  def test_a_branch_on_a_conjunction_is_a_chain_of_branches
    f = function("chain", %w[i64 i64], "i64") do |f, x, y|
      a = f.icmp("slt", x, f.iconst("i64", 10))
      c = f.icmp("sgt", f.iadd(y, f.iconst("i64", 1)), f.iconst("i64", 3))
      yes = f.label
      no = f.label
      f.brif(f.band(a, c), yes, no)
      f.switch(yes)
      f.ret(f.iconst("i64", 1))
      f.switch(no)
      f.ret(f.iconst("i64", 0))
    end
    was = [[1, 9], [20, 9], [1, 1]].map { |args| answer(f, args) }
    Zr::IR::Passes.prepare(f, strict: true)
    assert_equal 4, f.blocks.size
    assert_equal %i[brif], f.blocks[0].insts.map(&:op).last(1)
    assert_equal 1, f.blocks[0].insts.count { |i| i.op == :icmp }
    assert_equal %i[iadd iconst icmp brif], f.blocks[1].insts.map(&:op)
    assert_equal was, [[1, 9], [20, 9], [1, 1]].map { |args| answer(f, args) }
    assert_equal [1, 0, 0], was
  end

  # `x & 1` asks for one bit of `x`. Branches on `x` and on 1 would not.
  def test_a_branch_on_a_bit_is_no_conjunction
    f = function("odd", %w[i64], "i64") { |f, x| odd_or(f, x) { |v| f.ret(v) } }
    Zr::IR::Passes.prepare(f, strict: true)

    assert_equal [4, 2, 0], [3, 2, 0].map { |x| answer(f, [x]) }
  end

  def test_disjunction_branch_tests_second_only_when_first_fails
    f = function("either", %w[i64 i64], "i64") do |f, x, y|
      a = f.icmp("slt", x, f.iconst("i64", 10))
      c = f.icmp("sgt", y, f.iconst("i64", 3))
      yes = f.label
      no = f.label
      f.brif(f.bor(a, c), yes, no)
      f.switch(yes)
      f.ret(f.iconst("i64", 1))
      f.switch(no)
      f.ret(f.iconst("i64", 0))
    end
    Zr::IR::Passes.prepare(f, strict: true)
    first = f.blocks[0].insts.last
    assert_equal :brif, first.op
    assert_equal f.blocks[1].name, first.targets[1][0]
    assert_equal %i[iconst icmp brif], f.blocks[1].insts.map(&:op)
    assert_equal [1, 1, 0], [[1, 1], [20, 9], [20, 1]].map { |args| answer(f, args) }
  end

  # Three tests in one become three branches. The second and third branch
  # each come after the one before, however the disjunction nests.
  def test_a_branch_on_three_tests_is_three_branches
    f = function("three", %w[i64 i64 i64], "i64") do |f, x, y, z|
      a = f.icmp("slt", x, f.iconst("i64", 10))
      b = f.icmp("sgt", y, f.iconst("i64", 3))
      c = f.icmp("eq", z, f.iconst("i64", 0))
      yes = f.label
      no = f.label
      f.brif(f.bor(f.bor(a, b), c), yes, no)
      f.switch(yes)
      f.ret(f.iconst("i64", 1))
      f.switch(no)
      f.ret(f.iconst("i64", 0))
    end
    args = [[1, 1, 1], [20, 9, 1], [20, 1, 0], [20, 1, 1]]
    was = args.map { |a| answer(f, a) }
    Zr::IR::Passes.prepare(f, strict: true)
    assert_equal 0, ops(f).count(:bor)
    tests = f.blocks.select { |b| b.insts.last.op == :brif }
    assert_equal 3, tests.size
    assert_equal [1, 1, 1], tests.map { |b| b.insts.count { |i| i.op == :icmp } }, "one compare a branch"
    assert_equal was, args.map { |a| answer(f, a) }
    assert_equal [1, 1, 1, 0], was
  end

  # When other code also reads the second test of a conjunction, that test
  # stays before the branch chain. The other reader needs it on both paths
  # of the first test.
  def test_a_second_test_read_elsewhere_stays_ahead_of_the_chain
    f = function("shared", %w[i64 i64], "i64") do |f, x, y|
      a = f.icmp("slt", x, f.iconst("i64", 10))
      c = f.icmp("sgt", y, f.iconst("i64", 3))
      yes = f.label
      no = f.label
      f.brif(f.band(a, c), yes, no)
      f.switch(yes)
      f.ret(f.iconst("i64", 1))
      f.switch(no)
      f.ret(f.uextend("i64", c))
    end
    Zr::IR::Passes.prepare(f, strict: true)
    assert_equal 2, f.entry_block.insts.count { |i| i.op == :icmp }, "both tests stay in the entry"
    assert_equal [1, 1, 0], [[1, 9], [20, 9], [20, 1]].map { |args| answer(f, args) }
  end

  def test_blocks_fold_away
    f = function("blocks", %w[i64], "i64") do |f, x|
      # An unreachable arm, a block that only jumps to the next block, and
      # a join that has one predecessor after the arm is removed.
      join, (y,) = f.block(%w[i64])
      hop = f.label
      dead = f.label
      f.brif(f.iconst("i8", 1), hop, dead)
      f.switch(hop)
      f.jump(join, [x])
      f.switch(dead)
      f.jump(join, [f.iconst("i64", 7)])
      f.switch(join)
      f.ret(f.iadd(y, f.iconst("i64", 1)))
    end
    Zr::IR::Passes.prepare(f, strict: true)
    assert_equal 1, f.blocks.size
    assert_equal %i[iconst iadd return], ops(f)
    assert_equal 6, answer(f, [5])
  end

  # A block joined into a predecessor that comes after it in the layout.
  # The joined instructions keep the position of the block, before the
  # blocks that read the values they define.
  def test_a_block_joined_into_a_later_predecessor_keeps_its_place
    f = function("place", %w[i8 i8 i64], "i64") do |f, c1, c2, x|
      p, (y,) = f.block(%w[i64])
      q = f.label
      r = f.label
      b = f.label
      c = f.label
      d = f.label
      f.brif(c1, q, r)
      f.switch(b)
      z = f.iadd(y, f.iconst("i64", 1))
      f.brif(c2, c, d)
      f.switch(c)
      f.ret(z)
      f.switch(d)
      f.ret(f.imul(z, z))
      f.switch(q)
      f.jump(p, [f.iadd(x, x)])
      f.switch(r)
      f.jump(p, [x])
      f.switch(p)
      f.jump(b)
    end
    was = [[1, 0, 5], [0, 1, 5]].map { |args| answer(f, args) }
    Zr::IR::Passes.prepare(f, strict: true)
    adds = f.blocks.index { |blk| blk.insts.any? { |i| i.op == :iadd && i.args.include?("v3") } }
    returns = f.blocks.index { |blk| blk.insts.last.op == :return }
    assert_operator adds, :<, returns, "the join's instructions stand ahead of the block that reads them"
    assert_equal was, [[1, 0, 5], [0, 1, 5]].map { |args| answer(f, args) }
    assert_equal [121, 6], was
  end

  # The exit of a `begin ... end while` loop: the lowering lays it out
  # before the block that defines a value, and its one predecessor (which
  # that block dominates) after. The join must not move the predecessor,
  # and the reader of the value, above the definition.
  def test_a_join_never_moves_a_reader_above_the_block_that_defines_its_value
    f = function("dominated", %w[i8 i8 i64], "i64") do |f, c1, c2, x|
      done = f.label
      body = f.label
      latch = f.label
      other = f.label
      tail = f.label
      f.brif(c1, body, other)
      # An instruction, so the exit is not a hop that the pass bypasses.
      f.switch(done)
      f.band(x, x)
      f.jump(tail)
      f.switch(body)
      v = f.iadd(x, f.iconst("i64", 1))
      f.brif(c2, latch, other)
      f.switch(latch)
      f.jump(done)
      f.switch(other)
      f.ret(f.iconst("i64", 0))
      f.switch(tail)
      f.ret(f.iadd(v, v))
    end
    was = [[1, 1, 5], [1, 0, 5], [0, 1, 5]].map { |args| answer(f, args) }
    Zr::IR::Passes.prepare(f, strict: true)
    assert_equal [12, 0, 0], was
    assert_equal was, [[1, 1, 5], [1, 0, 5], [0, 1, 5]].map { |args| answer(f, args) }
    x = f.args[2]
    defines = f.blocks.index { |b| b.insts.any? { |i| i.op == :iadd && i.args.include?(x) } }
    reads = f.blocks.index { |b| b.insts.any? { |i| i.op == :iadd && i.args.none?(x) } }
    assert_operator defines, :<=, reads, "the definition comes first in the layout"
  end

  # The match loop's shape: an inlined def returns a constant to a join,
  # and the join tests it. The edge with the constant goes straight to
  # the block that the tests choose.
  def test_an_edge_with_a_constant_skips_the_tests_of_its_join
    f = threaded_join(next_reads_join: false)
    was = [[5, 1], [1, 0], [5, 0], [0, 0]].map { |args| answer(f, args) }
    Zr::IR::Passes.prepare(f, strict: true)
    assert_equal [7, 100, 5, 7], was
    assert_equal was, [[5, 1], [1, 0], [5, 0], [0, 0]].map { |args| answer(f, args) }
    taken = f.blocks.find { |b| b.name == f.entry_block.insts.last.targets[0][0] }
    assert_equal :return, taken.insts.last.op, "the constant's edge goes to the block that returns 7"
    refute(taken.insts.any? { |i| i.op == :icmp }, "the constant's edge has no compare")
  end

  # The same, but the chosen block reads the join's parameter, which the
  # join defines. So the edge must still pass the join.
  def test_an_edge_keeps_its_join_when_the_target_reads_the_join
    f = threaded_join(next_reads_join: true)
    was = [[5, 1], [1, 0], [5, 0], [0, 0]].map { |args| answer(f, args) }
    Zr::IR::Passes.prepare(f, strict: true)
    assert_equal was, [[5, 1], [1, 0], [5, 0], [0, 0]].map { |args| answer(f, args) }
    assert(f.blocks.any? { |b| b.insts.any? { |i| i.op == :icmp } }, "the join's compare stays")
  end

  # `Switches`: a chain of `==` on one value, as a `case` of opcodes, is
  # one jump table.
  def test_a_chain_of_equal_tests_becomes_a_jump_table
    f = equal_chain([1, 2, 3, 5, 6])
    inputs = [-1, 0, 1, 2, 3, 4, 5, 6, 7, 1 << 40].zip
    was = inputs.map { |args| answer(f, args) }
    Zr::IR::Passes.prepare(f, strict: true)
    assert_equal [0, 0, 1, 2, 3, 0, 4, 5, 0, 0], was
    assert_equal was, inputs.map { |args| answer(f, args) }
    assert_equal 1, ops(f).count(:switch)
    refute_includes ops(f), :icmp
  end

  # A byte's tree, with a range test in it, as the regexp VM's dispatch:
  # the table covers each byte that a range test sends to its own leaf.
  def test_a_tree_of_tests_on_a_byte_becomes_one_table
    f = function("byte_tree", %w[i8], "i64") do |f, b|
      x = f.uextend("i64", b)
      low, high = f.label, f.label
      f.brif(f.icmp("ult", x, f.iconst("i64", 4)), low, high)
      f.switch(low)
      f.ret(f.iconst("i64", 40))
      f.switch(high)
      chain(f, x, [7, 9, 10, 12])
    end
    inputs = (0..255).to_a.zip
    was = inputs.map { |args| answer(f, args) }
    Zr::IR::Passes.prepare(f, strict: true)
    assert_equal was, inputs.map { |args| answer(f, args) }
    assert_equal 1, ops(f).count(:switch)
  end

  # Three tests or fewer stay as compares.
  def test_a_short_chain_stays_a_chain
    f = equal_chain([1, 2, 3])
    Zr::IR::Passes.prepare(f, strict: true)
    refute_includes ops(f), :switch
    assert_equal [1, 2, 3, 0], [1, 2, 3, 4].map { |x| answer(f, [x]) }
  end

  def equal_chain(keys)
    function("chain", %w[i64], "i64") { |f, x| chain(f, x, keys) }
  end

  # `if x == keys[0] then 1 elsif x == keys[1] then 2 … else 0`.
  def chain(f, x, keys)
    keys.each_with_index do |k, n|
      yes, no = f.label, f.label
      f.brif(f.icmp("eq", x, f.iconst("i64", k)), yes, no)
      f.switch(yes)
      f.ret(f.iconst("i64", n + 1))
      f.switch(no)
    end
    f.ret(f.iconst("i64", 0))
  end

  def threaded_join(next_reads_join:)
    function("threaded", %w[i64 i8], "i64") do |f, x, c|
      join, (r,) = f.block(%w[i64])
      known = f.label
      unknown = f.label
      fail = f.label
      more = f.label
      other = f.label
      done = f.label
      f.brif(c, known, unknown)
      f.switch(known)
      f.jump(join, [f.iconst("i64", 0)])
      f.switch(unknown)
      f.jump(join, [x])
      f.switch(join)
      f.brif(f.icmp("eq", r, f.iconst("i64", 1)), fail, more)
      f.switch(fail)
      f.ret(f.iconst("i64", 100))
      f.switch(more)
      f.brif(f.icmp("ne", r, f.iconst("i64", 0)), other, done)
      f.switch(other)
      f.ret(r)
      f.switch(done)
      f.ret(next_reads_join ? f.iadd(r, f.iconst("i64", 7)) : f.iconst("i64", 7))
    end
  end

  def test_a_select_between_one_value_is_that_value
    f = function("same", %w[i8 i64], "i64") do |f, c, x|
      f.ret(f.csel(c, x, x))
    end
    Zr::IR::Passes.prepare(f, strict: true)
    assert_equal %i[return], ops(f)
    assert_equal ["v1"], f.entry_block.insts.first.args
  end

  # `Statics`: a word that the kernel keeps in a static (`bss` here), and
  # a program that returns the words it read.
  def static(name, bytes = "\0".b * 8) = Zr::Obj::Datum.new("zr_static_#{name}", :data, bytes, align: 16)

  def answer_with(functions, data, args)
    Zr::IR::Interp.new(functions, data: data).answer(functions[0].name, args)
  end

  def loads(f) = f.blocks.flat_map { |b| b.insts.select { |i| i.op == :load } }

  # The gate word is read from its register on each iteration of a loop
  # that has a call on one arm that writes the word. Each read stays where
  # it is, no pass moves or merges a read, and the loop head has no
  # parameter for the word. The interpreter reads the static. Every write
  # also stores to the static, and the entry from foreign code loads it.
  def test_the_gate_word_is_read_out_of_its_register
    bump = function("bump", [], nil) do |f|
      at = f.symbol_addr(f.symbol("zr_static_gates"))
      word = f.iadd(f.gates, f.iconst("i64", 1))
      f.store(word, at, region: :gates)
      f.gates_set(word)
      f.ret
    end
    f = function("tally", %w[i64], "i64") do |f, n|
      f.gates_enter(f.fetch("i64", f.symbol_addr(f.symbol("zr_static_gates")), region: :gates))
      head, (i, acc) = f.block(%w[i64 i64])
      body = f.label
      slow = f.label
      go = f.label
      done = f.label
      f.jump(head, [f.iconst("i64", 0), f.iconst("i64", 0)])
      f.switch(head)
      f.brif(f.icmp("slt", i, n), body, done)
      f.switch(body)
      sum = f.iadd(acc, f.gates)
      f.brif(f.icmp("eq", i, f.iconst("i64", 2)), slow, go)
      f.switch(slow)
      f.call(f.callee("bump", [], nil), [])
      f.jump(go)
      f.switch(go)
      f.jump(head, [f.iadd(i, f.iconst("i64", 1)), f.iadd(sum, f.gates)])
      f.switch(done)
      f.ret(acc)
    end
    was = answer_with([f, bump], [static("gates", [3].pack("q<"))], [5])
    Zr::IR::Passes.prepare(f, strict: true)
    Zr::IR::Passes.prepare(bump, strict: true)
    assert_equal 2, ops(f).count(:gates)
    assert_equal 1, loads(f).size, "the entry's load alone"
    assert_equal 2, f.blocks.find { |b| b.params.size == 2 }.params.size, "the head carries the counts alone"
    assert_equal %i[symbol_value gates iconst iadd store gates_set return], ops(bump)
    assert_equal was, answer_with([f, bump], [static("gates", [3].pack("q<"))], [5])
    assert_equal 3 + 3 + 3 + 3 + 3 + 4 + 4 + 4 + 4 + 4, was
  end

  # `GVN` merges the loads of a static that is not a promoted word across
  # a call that cannot write it: here, the task pointer across an
  # allocation. The poll word next to it is volatile, so every load of it
  # stays, even two loads with nothing between them.
  def test_gvn_merges_static_loads_but_keeps_volatile_loads
    f = function("poll", [], "i64") do |f|
      at = f.symbol_addr(f.symbol("zr_static_current_task"))
      a = f.fetch("i64", at)
      b = f.fetch("i64", at, 8)
      f.call(f.callee("allocate", [], nil, effects: Zr::IR::Effects.bit(:heap)), [])
      c = f.fetch("i64", at)
      d = f.fetch("i64", at, 8)
      e = f.fetch("i64", at)
      f.ret(f.iadd(f.iadd(a, b), f.iadd(f.iadd(c, d), e)))
    end
    allocate = function("allocate", [], nil, &:ret)
    Zr::IR::Passes.prepare(f, strict: true)
    assert_equal [0, 8, 8], loads(f).map(&:offset).sort
    assert_equal 27, answer_with([f, allocate], [static("current_task", [7, 3].pack("q<q<"))], [])
  end

  # A load of a static reuses the earlier value across a store to a slot.
  # It does not reuse it across a call, or across a store through an
  # unknown address (here, one that a call returned), which can write any
  # word. A load just after a store of the word is the stored value.
  def test_static_load_is_reused_across_slot_store_but_not_call
    where = function("where", [], "i64") { |f| f.ret(f.symbol_value(f.symbol("zr_static_site_stamp"))) }
    f = function("stores", [], "i64") do |f|
      at = f.symbol_addr(f.symbol("zr_static_site_stamp"))
      f.store(f.iconst("i64", 4), at)
      a = f.fetch("i64", at)
      p = f.call_val(f.callee("where", [], "i64"), [])
      f.store(f.iconst("i64", 9), p)
      b = f.fetch("i64", at)
      f.store(f.iconst("i64", 1), f.stack_addr(f.slot(8)))
      c = f.fetch("i64", at)
      f.ret(f.iadd(a, f.iadd(b, c)))
    end
    Zr::IR::Passes.prepare(f, strict: true)
    assert_equal 1, loads(f).size, "the first read is the stored 4; the read after the slot store is the one before it"
    assert_equal 4 + 9 + 9, answer_with([f, where], [static("site_stamp")], [])
  end

  # A call whose effects cannot write the word does not make the reader
  # load it again. A call whose effects can write it does. A store through
  # a pointer that has its own region acts like the first call. A store
  # with no region can write everything.
  def test_static_load_is_reused_across_write_to_other_region
    f = function("effects", %w[i64], "i64") do |f, p|
      at = f.symbol_addr(f.symbol("zr_static_site_stamp"))
      a = f.fetch("i64", at)
      f.call(f.callee("allocate", [], nil, effects: Zr::IR::Effects.bit(:heap) | Zr::IR::Effects.bit(:malloc)), [])
      f.store(f.iconst("i64", 1), p, 8, region: :heap)
      b = f.fetch("i64", at)
      f.call(f.callee("send", [], nil), [])
      c = f.fetch("i64", at)
      f.store(f.iconst("i64", 2), p, 16)
      d = f.fetch("i64", at)
      f.ret(f.iadd(f.iadd(a, b), f.iadd(c, d)))
    end
    Zr::IR::Passes.prepare(f, strict: true)
    assert_equal %i[symbol_value load call iconst store call load iconst store load iadd iadd iadd return], ops(f)
  end

  # `GVN`: a value computed in a dominator is reused, in either operand
  # order of a commutative opcode. A value computed in one arm of a branch
  # is not reused in the other arm.
  def test_a_value_computed_by_a_dominator_is_not_computed_again
    f = function("numbering", %w[i64 i64 i8], "i64") do |f, x, y, c|
      a = f.iadd(x, y)
      left = f.label
      right = f.label
      merge, (r,) = f.block(%w[i64])
      f.brif(c, left, right)
      f.switch(left)
      f.jump(merge, [f.imul(f.iadd(y, x), f.iconst("i64", 3))])
      f.switch(right)
      f.jump(merge, [f.imul(f.iadd(x, y), f.iconst("i64", 3))])
      f.switch(merge)
      f.ret(f.iadd(r, a))
    end
    was = [[2, 3, 1], [2, 3, 0]].map { |args| answer(f, args) }
    Zr::IR::Passes.prepare(f, strict: true)
    assert_equal 1, ops(f).count(:iadd) - 1, "one sum, and the return's"
    assert_equal 2, ops(f).count(:imul), "an arm's product is its own"
    assert_equal was, [[2, 3, 1], [2, 3, 0]].map { |args| answer(f, args) }
    assert_equal [20, 20], was
  end

  # A load reuses the earlier value only across code that cannot write its
  # region: a store to another region, or a call that does not write it.
  # A store to its region on any path between makes it load again.
  def test_a_load_is_read_again_only_across_what_cannot_write_it
    f = function("reloads", %w[i64 i8], "i64") do |f, p, c|
      a = f.fetch("i64", p, 8, region: :heap)
      f.store(f.iconst("i64", 1), p, 16, region: :malloc)
      f.call(f.callee("allocate", [], nil, effects: Zr::IR::Effects.bit(:malloc)), [])
      b = f.fetch("i64", p, 8, region: :heap)
      left = f.label
      right = f.label
      merge = f.label
      f.brif(c, left, right)
      f.switch(left)
      f.store(f.iconst("i64", 2), p, 24, region: :heap)
      f.jump(merge)
      f.switch(right)
      f.jump(merge)
      f.switch(merge)
      d = f.fetch("i64", p, 8, region: :heap)
      f.ret(f.iadd(f.iadd(a, b), d))
    end
    Zr::IR::Passes.prepare(f, strict: true)
    assert_equal 2, loads(f).size, "the second load is the first; the one past the arm's store is not"
  end

  # A loop's header loads again what its body stores, whatever the
  # block before the loop loaded.
  def test_a_loop_header_loads_again_what_the_body_writes
    f = function("carried", %w[i64 i64], "i64") do |f, p, n|
      before = f.fetch("i64", p, region: :heap)
      head, (i, acc) = f.block(%w[i64 i64])
      body = f.label
      done = f.label
      f.jump(head, [f.iconst("i64", 0), before])
      f.switch(head)
      here = f.fetch("i64", p, region: :heap)
      f.brif(f.icmp("slt", i, n), body, done)
      f.switch(body)
      f.store(f.iadd(here, f.iconst("i64", 1)), p, region: :heap)
      f.jump(head, [f.iadd(i, f.iconst("i64", 1)), f.iadd(acc, here)])
      f.switch(done)
      f.ret(f.iadd(acc, here))
    end
    Zr::IR::Passes.prepare(f, strict: true)
    assert_equal 2, loads(f).size
  end

  # `LICM`: a value that a loop computes the same on each iteration (a
  # product of two values from outside the loop, or a load of a word that
  # the loop cannot write) is computed once, in a block before the loop
  # head. Each iteration reads those values.
  def test_licm_moves_loop_invariant_values_before_the_loop
    f = function("hoisted", %w[i64 i64], "i64") do |f, n, m|
      word = f.symbol_addr(f.symbol("zr_static_word"))
      stamp = f.symbol_addr(f.symbol("zr_static_site_stamp"))
      head, (i, acc) = f.block(%w[i64 i64])
      body = f.label
      done = f.label
      f.jump(head, [f.iconst("i64", 0), f.iconst("i64", 0)])
      f.switch(head)
      f.brif(f.icmp("slt", i, n), body, done)
      f.switch(body)
      f.store(i, stamp)
      step = f.iadd(f.imul(m, f.iconst("i64", 3)), f.fetch("i64", word))
      f.jump(head, [f.iadd(i, f.iconst("i64", 1)), f.iadd(acc, step)])
      f.switch(done)
      f.ret(acc)
    end
    data = [static("word", [7].pack("q<")), static("site_stamp")]
    was = answer_with([f], data, [4, 5])
    Zr::IR::Passes.prepare(f, strict: true)
    loops = f.analysis.loops
    assert_equal 1, loops.size
    %i[imul load].each do |op|
      at = f.blocks.find { |b| b.insts.any? { |i| i.op == op } }
      refute_includes loops[0].body, at.name, "the #{op} is before the loop"
    end
    assert_equal was, answer_with([f], data, [4, 5])
    assert_equal 88, was
  end

  # The block that takes what leaves a loop passes on what the one block
  # before it gives: the loop still names those values, so a later pass
  # sees that they are the same.
  def test_the_block_before_a_loop_takes_no_parameters
    f = function("named", %w[i64 i64], "i64") do |f, n, m|
      head, (i, acc) = f.block(%w[i64 i64])
      body = f.label
      done = f.label
      f.jump(head, [n, m])
      f.switch(head)
      f.brif(f.icmp("sgt", i, f.iconst("i64", 0)), body, done)
      f.switch(body)
      f.jump(head, [f.isub(i, f.iconst("i64", 1)), f.iadd(acc, f.imul(m, m))])
      f.switch(done)
      f.ret(acc)
    end
    was = answer_with([f], [], [3, 5])
    Zr::IR::LICM.run(f)
    before = f.blocks.find { |b| b.insts.any? { |i| i.op == :imul } }

    assert_empty before.params
    assert_equal f.blocks[0].params.map(&:first), before.insts.last.targets[0][1]
    assert_equal was, answer_with([f], [], [3, 5])
  end

  # The two ways through a loop have the same product. The block before the
  # loop has one of them, for both.
  def test_licm_moves_an_instruction_of_two_ways_once
    f = function("ways", %w[i64 i64], "i64") do |f, n, m|
      head, (i, acc) = f.block(%w[i64 i64])
      body = f.label
      odd = f.label
      even = f.label
      done = f.label
      f.jump(head, [n, f.iconst("i64", 0)])
      f.switch(head)
      f.brif(f.icmp("sgt", i, f.iconst("i64", 0)), body, done)
      f.switch(body)
      left = f.isub(i, f.iconst("i64", 1))
      f.brif(f.band(i, f.iconst("i64", 1)), odd, even)
      [[odd, :iadd], [even, :isub]].each do |way, op|
        f.switch(way)
        square = f.imul(m, m)
        f.jump(head, [left, f.public_send(op, acc, f.imul(square, m))])
      end
      f.switch(done)
      f.ret(acc)
    end
    was = answer_with([f], [], [5, 3])
    Zr::IR::LICM.run(f)

    assert_equal([2], f.blocks.map { |b| b.insts.count { |i| i.op == :imul } }.reject(&:zero?))
    assert_equal was, answer_with([f], [], [5, 3])
    assert_equal 27, was
  end

  # Each value that leaves a loop is live through all of it, so `LICM`
  # moves at most `LICM::LIMIT` out of one loop. The rest stay in it.
  def test_licm_moves_a_limited_number_of_values
    limit = Zr::IR::LICM::LIMIT
    f = function("many", %w[i64 i64], "i64") do |f, n, m|
      head, (i, acc) = f.block(%w[i64 i64])
      body = f.label
      done = f.label
      f.jump(head, [f.iconst("i64", 0), f.iconst("i64", 0)])
      f.switch(head)
      f.brif(f.icmp("slt", i, n), body, done)
      f.switch(body)
      sum = (1..(limit + 20)).reduce(acc) { |a, k| f.iadd(a, f.imul(m, f.iconst("i64", (2 * k) + 1001))) }
      f.jump(head, [f.iadd(i, f.iconst("i64", 1)), sum])
      f.switch(done)
      f.ret(acc)
    end
    was = answer_with([f], [], [2, 3])
    Zr::IR::LICM.run(f)
    loop_blocks = f.analysis.loops[0].body
    inside, outside = f.blocks.partition { |b| loop_blocks.include?(b.name) }
    products = [inside, outside].map { |blocks| blocks.sum { |b| b.insts.count { |i| i.op == :imul } } }
    assert_equal [20, limit], products
    assert_equal was, answer_with([f], [], [2, 3])
  end

  # A compare that only a branch reads stays in the loop, where the
  # backend folds it into the branch. The sum that it guards, which the
  # arm reads, moves out.
  def test_a_test_only_a_branch_reads_stays_in_the_loop
    f = function("tested", %w[i64 i64], "i64") do |f, n, m|
      head, (i, acc) = f.block(%w[i64 i64])
      body = f.label
      big = f.label
      small = f.label
      done = f.label
      f.jump(head, [f.iconst("i64", 0), f.iconst("i64", 0)])
      f.switch(head)
      f.brif(f.icmp("slt", i, n), body, done)
      f.switch(body)
      f.brif(f.icmp("sgt", m, f.iconst("i64", 2)), big, small)
      f.switch(big)
      f.jump(head, [f.iadd(i, f.iconst("i64", 1)), f.iadd(acc, f.iadd(m, f.iconst("i64", 4)))])
      f.switch(small)
      f.jump(head, [f.iadd(i, f.iconst("i64", 1)), acc])
      f.switch(done)
      f.ret(acc)
    end
    Zr::IR::Passes.prepare(f, strict: true)
    body = f.analysis.loops[0].body
    inside = f.blocks.select { |b| body.include?(b.name) }.flat_map(&:insts).map(&:op)
    assert_equal 2, inside.count(:icmp), "the loop's own test and the branch's"
    assert_equal 3, inside.count(:iadd), "two counts and the accumulation; `m + 4` moved out"
    assert_equal [21, 0], [[3, 3], [3, 1]].map { |args| answer(f, args) }
  end

  # A load that the loop test guards (a word behind a pointer that the
  # head checks for null) stays after the test. A load of the volatile
  # region stays where it is. A word that a store before the loop writes,
  # and the loop does not, is the stored value: no load reads it.
  def test_guarded_and_volatile_loads_stay_in_the_loop
    f = function("guarded", %w[i64 i64], "i64") do |f, p, r|
      poll = f.symbol_addr(f.symbol("zr_static_current_task"))
      f.store(f.iconst("i64", 1), r, 16, region: :malloc)
      head, (q, acc) = f.block(%w[i64 i64])
      body = f.label
      done = f.label
      f.jump(head, [p, f.iconst("i64", 0)])
      f.switch(head)
      f.brif(f.icmp("ne", q, f.iconst("i64", 0)), body, done)
      f.switch(body)
      pending = f.fetch("i64", poll, 8)
      sum = f.iadd(f.iadd(f.fetch("i64", q, region: :heap), pending), f.fetch("i64", r, 16, region: :malloc))
      f.jump(head, [f.fetch("i64", q, 8, region: :heap), f.iadd(acc, sum)])
      f.switch(done)
      f.ret(acc)
    end
    Zr::IR::Passes.prepare(f, strict: true)
    loops = f.analysis.loops
    assert_equal 1, loops.size
    inside, outside = loads(f).partition { |i| loops[0].body.include?(f.blocks.find { |b| b.insts.include?(i) }.name) }
    assert_empty outside, "the stored word is the stored value"
    assert_equal 3, inside.size, "the poll word and the two behind the tested pointer"
  end

  # An address that reaches a call, or a store of part of the word,
  # keeps every load of the word.
  def test_loads_stay_when_address_escapes_or_store_is_partial
    escapes = function("escapes", [], "i64") do |f|
      stamp = f.symbol_addr(f.symbol("zr_static_site_stamp"))
      a = f.fetch("i64", stamp)
      f.call(f.callee("take", %w[i64], nil), [stamp])
      f.ret(f.iadd(a, f.fetch("i64", stamp)))
    end
    part = function("part", [], "i64") do |f|
      stamp = f.symbol_addr(f.symbol("zr_static_site_stamp"))
      a = f.fetch("i64", stamp)
      f.store(f.iconst("i32", 1), stamp)
      f.ret(f.iadd(a, f.fetch("i64", stamp)))
    end
    [escapes, part].each do |f|
      Zr::IR::Passes.prepare(f, strict: true)
      assert_equal 2, loads(f).size, f.name
    end
  end
def test_inline_expands_small_leaf_and_keeps_calls_in_a_cycle
  plus = function("plus_one", %w[i64], "i64") { |f, x| f.ret(f.iadd(x, f.iconst("i64", 1))) }
  twice = function("twice_plus", %w[i64], "i64") do |f, x|
    a = f.call_val(f.callee("plus_one", %w[i64], "i64", effects: 0), [x])
    f.ret(f.call_val(f.callee("plus_one", %w[i64], "i64", effects: 0), [f.imul(a, f.iconst("i64", 2))]))
  end
  caller = function("caller", %w[i64], "i64") do |f, x|
    f.ret(f.call_val(f.callee("twice_plus", %w[i64], "i64", effects: 0), [x]))
  end
  loop_a = function("ping", %w[i64], "i64") { |f, x| f.ret(f.call_val(f.callee("pong", %w[i64], "i64", effects: 0), [x])) }
  loop_b = function("pong", %w[i64], "i64") { |f, x| f.ret(f.call_val(f.callee("ping", %w[i64], "i64", effects: 0), [x])) }
  functions = [plus, twice, caller, loop_a, loop_b]
  was = Zr::IR::Interp.new(functions).answer("caller", [20])
  Zr::IR::Passes.inline(functions).each { |f| Zr::IR::Passes.prepare(f, strict: true) }
  refute_includes ops(caller), :call
  refute_includes ops(twice), :call
  assert_includes ops(loop_a), :call
  assert_equal was, Zr::IR::Interp.new(functions).answer("caller", [20])
  assert_equal 43, was
end

  # A leaf that keeps a value in its own slot is inlined, and its slot
  # becomes a slot of the caller. A leaf with large slots stays a call.
  def test_inline_expands_leaf_with_small_slot_but_not_large_slot
    through = function("through_slot", %w[i64], "i64") do |f, x|
      at = f.stack_addr(f.slot(8))
      f.store(x, at)
      f.ret(f.iadd(f.fetch("i64", at), f.iconst("i64", 1)))
    end
    buffer = function("through_buffer", %w[i64], "i64") do |f, x|
      at = f.stack_addr(f.slot(Zr::IR::Passes::Inline::SLOT_BYTES + 8))
      f.store(x, at)
      f.ret(f.fetch("i64", at))
    end
    caller = function("caller", %w[i64], "i64") do |f, x|
      a = f.call_val(f.callee("through_slot", %w[i64], "i64", effects: 0), [x])
      f.ret(f.iadd(a, f.call_val(f.callee("through_buffer", %w[i64], "i64", effects: 0), [x])))
    end
    functions = [through, buffer, caller]
    Zr::IR::Passes.inline(functions).each { |f| Zr::IR::Passes.prepare(f, strict: true) }

    assert_equal 1, ops(caller).count(:call)
    assert_equal 1, caller.slots.size
    assert_equal 41, Zr::IR::Interp.new(functions).answer("caller", [20])
  end

  # A small function that calls another one as its last act, or on a slow
  # path, is a fast path with a way out: a caller gets a copy of it. One
  # that goes on after its call stays a call.
  def test_inline_expands_a_fast_path_and_keeps_its_slow_call
    other = function("other", %w[i64], "i64") { |f, x| 40.times { x = f.imul(x, x) } && f.ret(x) }
    last = function("last_call", %w[i64], "i64") { |f, x| odd_or(f, x) { |v| f.ret(f.call_val(f.callee("other", %w[i64], "i64"), [v])) } }
    slow = function("slow_call", %w[i64], "i64") do |f, x|
      odd_or(f, x, f.cold(f.label)) { |v| f.ret(f.iadd(f.call_val(f.callee("other", %w[i64], "i64"), [v]), v)) }
    end
    goes_on = function("goes_on", %w[i64], "i64") { |f, x| odd_or(f, x) { |v| f.ret(f.iadd(f.call_val(f.callee("other", %w[i64], "i64"), [v]), v)) } }
    caller = function("caller", %w[i64], "i64") do |f, x|
      f.ret([last, slow, goes_on].map { |g| f.call_val(f.callee(g.name, %w[i64], "i64"), [x]) }.reduce { |a, b| f.iadd(a, b) })
    end
    functions = [other, last, slow, goes_on, caller]
    was = [21, 2].map { |x| Zr::IR::Interp.new(functions).answer("caller", [x]) }
    Zr::IR::Passes.inline(functions).each { |f| Zr::IR::Passes.prepare(f, strict: true) }

    assert_equal %w[goes_on other other], callees(caller).sort
    assert_equal was, [21, 2].map { |x| Zr::IR::Interp.new(functions).answer("caller", [x]) }
  end

  # An odd argument plus one, or what the block returns for an even one.
  def odd_or(f, x, even = f.label)
    odd = f.label
    f.brif(f.band(x, f.iconst("i64", 1)), odd, even)
    f.switch(odd)
    f.ret(f.iadd(x, f.iconst("i64", 1)))
    f.switch(even)
    yield x
  end

  # The function that each call in `f` names.
  def callees(f)
    f.blocks.flat_map(&:insts).filter_map { |i| f.callees.fetch(i.callee.delete_prefix("fn").to_i).symbol if i.op == :call }
  end

  # A leaf that sees the frames below its own stays a call: in its caller,
  # its loads and stores would be plain ones, and the passes would not know
  # that a store into a frame has a reader.
  def test_inline_keeps_a_leaf_that_sees_the_frames
    top = function("top_line", %w[i64], "i64") { |f, task| f.ret(f.fetch("i64", f.fetch("i64", task), 16)) }
    top.peeks = true
    caller = function("caller", %w[i64], "i64") do |f, task|
      effects = Zr::IR::Effects::FRAMES
      f.ret(f.call_val(f.callee("top_line", %w[i64], "i64", effects: effects), [task]))
    end
    Zr::IR::Passes.inline([top, caller]).each { |f| Zr::IR::Passes.prepare(f, strict: true) }

    assert_equal 1, ops(caller).count(:call)
  end

  # A variadic function's va_list holds its own frame's arguments, so a
  # leaf that reads it stays a call: in its caller they would be the
  # caller's.
  def test_inline_keeps_a_leaf_that_reads_its_variadic_arguments
    args = function("first_variadic_arg", [], "i64") { |f| f.ret(f.fetch("i64", f.va_list(f.slot(8), 0))) }
    caller = function("caller", [], "i64") { |f| f.ret(f.call_val(f.callee("first_variadic_arg", [], "i64"), [])) }
    Zr::IR::Passes.inline([args, caller]).each { |f| Zr::IR::Passes.prepare(f, strict: true) }

    assert_equal 1, ops(caller).count(:call)
    assert_includes ops(args), :va_list
  end
end
