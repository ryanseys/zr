# frozen_string_literal: true

require "test_helper"
require_relative "../../lib/zr/backend/native/sink"
require_relative "../../lib/zr/ir/verify"

# `Native::Sink` makes cheap values where they are read.
# `regalloc_differential_test.rb` runs random functions through it.
class NativeSinkTest < Minitest::Test
  def function(params, ret = "i64")
    f = Zr::IR::Function.new("sunk", params, ret)
    yield f, *f.args
    f.analysis.uses
    Zr::Backend::Native::Sink.run(f, Zr::IR::Frequency.new(f))
    Zr::IR::Verify.check(f, strict: true)
  end

  def ops(f, name) = f.block_named(name).insts.map(&:op)

  # Two branches on whether `x` is odd, with a call between them.
  def test_each_branch_has_its_own_compare
    f = function(["i64"]) do |f, x|
      g = f.callee("g", [], nil)
      odd, even, join, yes, no = Array.new(5) { f.label }
      @second = join
      test = f.icmp("ne", f.band(x, f.iconst("i64", 1)), f.iconst("i64", 0))
      f.brif(test, odd, even)
      [odd, even].each do |name|
        f.switch(name)
        f.call(g)
        f.jump(join)
      end
      f.switch(join)
      f.brif(test, yes, no)
      [yes, no].each_with_index do |name, i|
        f.switch(name)
        f.ret(f.iconst("i64", i))
      end
    end

    assert_equal %i[iconst band iconst icmp brif], ops(f, f.entry_block.name)
    assert_equal %i[band icmp brif], ops(f, @second)
    band, compare, branch = f.block_named(@second).insts
    assert_equal [band.results[0], compare.results[0]], [compare.args[0], branch.args[0]]
  end

  def test_a_compare_comes_just_before_its_branch
    f = function(["i64"]) do |f, x|
      yes, no = f.label, f.label
      test = f.icmp("eq", x, f.iconst("i64", 7))
      sum = f.iadd(x, x)
      f.brif(test, yes, no)
      f.switch(yes)
      f.ret(sum)
      f.switch(no)
      f.ret(f.imul(sum, sum))
    end

    assert_equal %i[iconst iadd icmp brif], ops(f, f.entry_block.name)
  end

  # `x + 1` and the word are read on slow paths only. The word at `other`
  # is read on the common path too, so the slow path loads it again.
  def test_a_slow_path_makes_what_only_it_reads
    f = function(["i64"]) do |f, x|
      g = f.callee("g", %w[i64 i64 i64], nil)
      word, other = %w[word other].map { |name| f.fetch("i64", f.symbol_value(f.symbol(name)), region: :fixed) }
      after = f.iadd(x, f.iconst("i64", 1))
      @slow = Array.new(2) { f.cold(f.label) }
      @slow.each_with_index do |name, i|
        go = f.label
        f.brif(f.icmp("eq", x, f.iconst("i64", i)), name, go)
        f.switch(name)
        f.call(g, [word, after, other])
        f.jump(go)
        f.switch(go)
      end
      f.ret(f.iadd(x, other))
    end

    assert_equal %i[load icmp brif], ops(f, f.entry_block.name) - %i[iconst symbol_value]
    @slow.each { |name| assert_equal %i[iadd load load], (ops(f, name) - %i[call jump]).sort }
  end

  # Moved, the sum of two values would keep both of them.
  def test_what_one_block_reads_moves_to_it
    f = function(%w[i64 i64]) do |f, x, y|
      @block, other = f.label, f.label
      twice = f.ishl(x, f.iconst("i64", 1))
      both = f.iadd(x, y)
      f.brif(y, @block, other)
      f.switch(@block)
      f.ret(f.iadd(twice, both))
      f.switch(other)
      f.ret(x)
    end

    assert_equal %i[ishl iadd return], ops(f, @block)
    assert_equal %i[iconst iadd brif], ops(f, f.entry_block.name)
  end

  def test_a_compare_goes_before_the_select_that_moved
    f = function(%w[i64 i64]) do |f, x, y|
      @slow = f.cold(f.label)
      other = f.label
      least = f.csel(f.icmp("slt", x, f.iconst("i64", 10)), x, y)
      f.brif(y, @slow, other)
      f.switch(@slow)
      f.ret(f.iadd(least, y))
      f.switch(other)
      f.ret(x)
    end

    assert_equal %i[icmp select iadd return], ops(f, @slow)
    assert_equal %i[iconst brif], ops(f, f.entry_block.name)
  end

  def test_a_value_does_not_move_into_a_loop
    f = function(["i64"]) do |f, x|
      head, (i,) = f.block(["i64"])
      done = f.label
      twice = f.ishl(x, f.iconst("i64", 1))
      f.jump(head, [f.iconst("i64", 0)])
      f.switch(head)
      @head = head
      more = f.iadd(i, twice)
      again = f.label
      f.brif(f.icmp("slt", more, f.iconst("i64", 100)), again, done)
      f.switch(again)
      f.jump(head, [more])
      f.switch(done)
      f.ret(i)
    end

    assert_includes ops(f, f.entry_block.name), :ishl
    refute_includes ops(f, @head), :ishl
  end
end
