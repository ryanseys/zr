# frozen_string_literal: true

require "test_helper"
require_relative "../../lib/zr/backend/aarch64"
require_relative "../../lib/zr/backend/x86_64"
require_relative "../../lib/zr/backend/native/placement"

# `Native::Placement` orders the blocks of a function, so that the common
# path has few jumps. `regalloc_differential_test.rb` runs random functions
# through it.
class NativePlacementTest < Minitest::Test
  Native = Zr::Backend::Native
  BACKENDS = [Zr::Backend::X86_64, Zr::Backend::Aarch64].freeze

  def function(params, ret = "i64")
    f = Zr::IR::Function.new("placed", params, ret)
    yield f, *f.args
    f
  end

  def order(f, onward = {}) = Native::Placement.of(f, Zr::IR::Frequency.new(f), onward).map(&:name)

  # `for i in 0...n; slow path if i == x; end`
  def looped
    function(%w[i64 i64]) do |f, n, x|
      head, (i,) = f.block(["i64"])
      body, after, done = Array.new(3) { f.label }
      slow = f.cold(f.label)
      f.jump(head, [f.iconst("i64", 0)])
      f.switch(head)
      f.brif(f.icmp("slt", i, n), body, done)
      f.switch(body)
      f.brif(f.icmp("eq", i, x), slow, after)
      f.switch(slow)
      f.call(f.callee("g", [], nil))
      f.jump(after)
      f.switch(after)
      f.jump(head, [f.iadd(i, f.iconst("i64", 1))])
      f.switch(done)
      f.ret(x)
      @names = { head: head, body: body, slow: slow, after: after, done: done }
    end
  end

  def test_the_end_of_a_loop_comes_before_its_test
    f = looped
    order = order(f)
    head, body, slow, after, done = @names.values_at(:head, :body, :slow, :after, :done)

    assert_equal f.entry_block.name, order.first
    assert_equal [body, after, head, done], order[order.index(body), 4]
    assert_equal slow, order.last
    assert_equal f.blocks.map(&:name).sort, order.sort
  end

  def test_a_slow_path_does_not_follow_the_common_one
    f = function(["i64"]) do |f, x|
      slow, other = f.cold(f.label), f.label
      f.brif(f.icmp("eq", x, f.iconst("i64", 1)), slow, other)
      f.switch(slow)
      f.jump(other)
      f.switch(other)
      f.ret(x)
      @slow = slow
      @other = other
    end

    assert_equal [f.entry_block.name, @other, @slow], order(f)
  end

  def test_a_block_without_code_has_no_place
    f = looped
    order = order(f, { @names[:after] => @names[:head] })

    refute_includes order, @names[:after]
    assert_equal [@names[:body], @names[:head]], order[order.index(@names[:body]), 2]
  end

  # A return on a slow path jumps to the epilogue of the common one.
  def test_one_function_has_few_epilogues
    f = function(["i64"]) do |f, x|
      list = Array.new(4) { f.cold(f.label) }
      list.each_with_index do |slow, n|
        onward = f.label
        f.brif(f.icmp("eq", x, f.iconst("i64", n)), slow, onward)
        f.switch(slow)
        f.ret(f.call_val(f.callee("g", ["i64"], "i64"), [x]))
        f.switch(onward)
      end
      f.ret(x)
    end
    code = Zr::Backend::Aarch64.assemble(f, Set.new).bytes

    assert_equal 1, code.unpack("V*").count(0xD65F03C0), "`ret`"
  end

  # Blocks that only jump, in a loop: `loop {}` keeps one jump.
  def test_an_empty_loop_is_a_jump_to_itself
    BACKENDS.each do |backend|
      f = function(["i64"]) do |f, x|
        one, two, done = Array.new(3) { f.label }
        f.brif(x, one, done)
        f.switch(one)
        f.jump(two)
        f.switch(two)
        f.jump(one)
        f.switch(done)
        f.ret(x)
      end

      refute_empty backend.assemble(f, Set.new).bytes
      refute_empty backend.assemble(f, Set.new, allocate: false).bytes
    end
  end
end
