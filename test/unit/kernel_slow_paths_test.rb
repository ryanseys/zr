# frozen_string_literal: true

require "test_helper"
require_relative "../../lib/zr/machine/lower"
require_relative "../support/ir_interp"

# How the lowering of the kernel finds its slow paths
# (`Zr::Machine::SlowPaths`), and that a test in an inlined def becomes
# branches in the def that calls it.
class KernelSlowPathsTest < Minitest::Test
  HEAD = <<~RUBY
    QUNDEF = 36

    module Libc
      #: () -> void
      def self.abort = Machine.import
    end

    slow :fail

    # The loops keep these three out of the defs that call them.
    #: (word) -> value
    def fail(n)
      while n > 9
        n -= 1
      end
      Machine.value(QUNDEF)
    end

    # Only an error.
    #: (word) -> value
    def refuse(n)
      while n > 99
        n -= 1
      end
      fail(n + 1)
    end

    # An error on one way only.
    #: (word) -> value
    def ask(n)
      while n > 99
        n -= 1
      end
      if n > 3
        return refuse(n)
      end
      Machine.value(20)
    end

    #: () -> void
    def die
      Libc.abort()
    end
  RUBY

  def unit(body)
    lower = Zr::Machine::Lower.new([["module Zr::Kern\n#{HEAD}\n#{body}\nend\n", "k.rb"]])
    lower.run
    lower
  end

  def function(body, name = "test") = unit(body).functions.find { |f| f.name == name }

  # The names of the defs that the cold blocks of a function call.
  def cold_calls(f)
    names = f.callees.to_h { |c| [c.fn, c.symbol] }
    f.blocks.select(&:cold).flat_map { |b| b.insts.filter_map { |i| names[i.callee] if i.op == :call } }
  end

  def test_a_def_is_slow_when_each_way_through_it_comes_to_a_slow_call
    paths = unit("").slow_paths

    assert paths.slow?("fail"), "declared"
    assert paths.slow?("refuse"), "calls nothing but a slow def"
    assert paths.slow?("die"), "ends the process"
    refute paths.slow?("ask"), "has another way"
  end

  def test_an_arm_that_only_fails_is_cold
    f = function(<<~RUBY)
      #: (word) -> value
      def test(n)
        if n < 0
          return refuse(n)
        end
        ask(n)
      end
    RUBY

    assert_equal ["refuse"], cold_calls(f)
  end

  def test_a_slow_def_is_called_however_small_it_is
    f = function(<<~RUBY)
      slow :grow

      #: (word) -> value
      def grow(n) = Machine.value(n + 1)

      #: (word) -> value
      def test(n)
        if n > 9
          return grow(n)
        end
        Machine.value(n)
      end
    RUBY

    assert_equal ["grow"], cold_calls(f)
  end

  def test_an_arm_that_can_leave_before_its_slow_call_is_not_cold
    f = function(<<~RUBY)
      #: (word) -> value
      def test(n)
        if n < 0
          if n == -4
            return Machine.value(4)
          end
          return refuse(n)
        end
        ask(n)
      end
    RUBY
    inner = f.blocks.find { |b| b.insts.any? { |i| i.op == :icmp && i.cond == "eq" } }

    refute inner.cold, "the arm that asks again"
    assert_equal ["refuse"], cold_calls(f), "what is left of it when the inner arm did not leave"
  end

  def test_what_follows_an_if_makes_its_arms_cold
    f = function(<<~RUBY)
      #: (word) -> value
      def test(n)
        if n < 9
          return ask(n)
        elsif n == 99
          n += 1
        end
        refuse(n)
      end
    RUBY
    compare, add, = f.blocks.select { |b| b.insts.any? { |i| i.op == :iadd || (i.op == :icmp && i.cond == "eq") } }

    assert_equal ["refuse"], cold_calls(f)
    assert compare.cold, "the test of the elsif"
    assert add.cold, "the arm that comes to the error"
  end

  def test_an_arm_that_passes_an_error_on_is_cold
    f = function(<<~RUBY)
      #: (word) -> value
      def test(n)
        v = ask(n)
        return v if v == QUNDEF
        if v == 20
          return v
        end
        ask(n + 1)
      end
    RUBY

    assert_equal 1, f.blocks.count(&:cold), "the arm of the undef test, and not the one of the other test"
  end

  def test_the_else_arm_can_be_the_slow_one
    f = function(<<~RUBY)
      #: (word) -> value
      def test(n)
        if n > 0
          ask(n)
        else
          refuse(n)
        end
      end
    RUBY

    assert_equal ["refuse"], cold_calls(f)
  end

  # The compares of a function, and what reads each: the branch itself, or
  # a word that keeps the answer.
  def readers(f)
    insts = f.blocks.flat_map(&:insts)
    compares = insts.filter_map { |i| i.results[0] if i.op == :icmp }
    compares.map { |v| insts.filter_map { |i| i.op if i.args.include?(v) } }
  end

  def test_an_inlined_test_branches_at_each_of_its_compares
    f = function(<<~RUBY)
      #: (word) -> bool
      def small_p(n)
        if n < 0
          return false
        end
        n < 9 || n == 99
      end

      #: (word) -> value
      def test(n)
        if small_p(n) && n != 5
          return ask(n)
        end
        Machine.value(0)
      end
    RUBY

    assert_equal [[:brif]] * 4, readers(f)
  end

  def test_an_inlined_test_gives_the_same_answers_as_the_def
    source = <<~RUBY
      #: (word) -> bool
      def odd_one(n)
        if (n & 1) == 0
          return n == 6
        end
        n > 2 ? n != 7 : n == 1
      end

      #: (word) -> word
      def branch(n)
        if odd_one(n)
          return 1
        end
        0
      end

      #: (word) -> word
      def branch_not(n)
        unless odd_one(n)
          return 1
        end
        0
      end
    RUBY
    interp = Zr::IR::Interp.new(unit(source).functions)
    want = (-3..9).map do |n|
      if n.even? then n == 6
      else n > 2 ? n != 7 : n == 1
      end
    end

    assert_equal(want.map { |t| t ? 1 : 0 }, (-3..9).map { |n| interp.answer("branch", [n]) })
    assert_equal(want.map { |t| t ? 0 : 1 }, (-3..9).map { |n| interp.answer("branch_not", [n]) })
  end
end
