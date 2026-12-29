# frozen_string_literal: true

require "test_helper"
require_relative "../../lib/zr/lower"

# `Hir::Kinds` guesses which operators of a unit get Integers and which get
# Floats. The lowering only orders its tests by the answer, so a wrong
# guess gives slow code and no wrong result. These tests are about speed.
class HirKindsTest < Minitest::Test
  Kinds = Zr::Hir::Kinds
  LETTERS = { 0 => "?", Kinds::INTEGER => "i", Kinds::FLOAT => "f", Kinds::INTEGER | Kinds::FLOAT => "n" }.freeze

  def test_literals_and_locals
    assert_kinds <<~RUBY
      x = 1.5
      n = 2
      x * n    # f i
      n + n    # i i
      -x       # f ?
      other - x # ? f
      y = n * 2.0 # i f
      y < x    # f f
    RUBY
  end

  # A Float in the result of an operator needs a Float in an operand.
  def test_the_result_of_an_operator
    assert_kinds <<~RUBY
      a = 1
      b = a + 1     # i i
      c = b * 0.5   # i f
      d = c - b     # f i
      e = d / other # f ?
      e > 1         # f i
      Math::PI * d  # f f
      Math.sqrt(a) + a # f i
    RUBY
  end

  # A value keeps its kinds on each way to a place, whatever the order.
  def test_the_ways_through_the_code
    assert_kinds <<~RUBY
      def pick(flag)
        v = flag ? 1.5 : 2.5
        w = case flag when 1 then 1 else 2 end
        r = begin; Float("1.5") * 1; rescue ArgumentError; 0.5; end # f i
        v * w     # f i
        r + v     # f f
        a, b = v, w
        a - b     # f i
      end
      sum = 0
      sum += 1.5 while sum < 3 # n i
      sum.zero? || sum - 1 # n i
    RUBY
  end

  def test_the_arguments_and_results_of_methods
    assert_kinds <<~RUBY
      p area(2.5, side: 3)
      def area(width, side:, scale: 0.5) = width * side * scale # f f
      def twice(v) = v + v # f f
      twice(area(1.5, side: 2)) - 1 # f i
      def count = 3
      count * count # i i
    RUBY
  end

  def test_the_instance_variables_of_a_class
    assert_kinds <<~RUBY
      class Body
        attr_reader :mass
        attr_accessor :speed
        def initialize(mass) = (@mass = mass; @speed = 0.0)
        def push(by) = @speed += by * mass # f f
        def energy = 0.5 * @mass           # f f
      end
      class Planet < Body
        def initialize(size) = super(size * 1.5) # i f
        def twice = @mass * 2              # f i
      end
      body = Planet.new(2)
      body.push(0.1)
      body.speed * body.mass               # f f
      Pair = Struct.new(:left, :right)
      pair = Pair.new(1.5, 2)
      pair.left * pair.right               # f i
    RUBY
  end

  def test_the_elements_of_arrays_and_the_blocks_of_the_core
    assert_kinds <<~RUBY
      row = [1.0, 2.0]
      row[0] * row.size                     # f i
      row.each { |v| v * 2 }                # f i
      row.each_with_index { |v, i| v * i }  # f i
      3.times { |i| i * i }                 # i i
      total = 0.0
      row.map { |v| v > 1 }                 # f i
      row.map { |v| v.to_i }.each { |v| v + v } # i i
      total = row.inject(0.0) { |sum, v| sum + v } # f f
      total - 1                             # f i
      grid = Array.new(2) { Array.new(2, 0.0) }
      grid[0][1] + 1                        # f i
      grid[0][1] += 2                       # f i
    RUBY
  end

  # The operator of another class gives what its body gives.
  def test_the_operators_of_the_program
    assert_kinds <<~RUBY
      class Vec
        attr_reader :x
        def initialize(x) = @x = x
        def *(by) = Vec.new(@x * by) # f f
        def dot(other) = @x * other.x # f f
      end
      v = Vec.new(1.5) * 2.0 # ? f
      v.dot(v) + 1 # f i
    RUBY
  end

  # A unit with no Float in sight is not read.
  def test_a_unit_without_floats
    assert_kinds <<~RUBY
      a = 1
      a + 2 # ? ?
    RUBY
  end

  # A local is best kept as a double when an operator makes its Float and
  # another one reads it. One that only passes a Float on is not.
  def test_the_locals_that_are_doubles
    source = <<~RUBY
      def length(points, scale)
        sum = 0.0
        count = 0
        points.each do |x, y|
          dx = x * scale
          kept = x
          sum += dx * dx
          count += 1
        end
        half = sum / 2.0
        last = half
        [last, kept, count]
      end
      length([[1.5, 2.5]], 2.0)
    RUBY

    assert_equal({ length: %i[sum], block: %i[dx] }, doubles(source))
  end

  private

  # Each operator of `source` has the kinds in the comment of its line: the
  # receiver, then the argument. A line with more operators has those of
  # the last one.
  def assert_kinds(source)
    body = Zr::Hir.build(source, "kinds.rb").body
    kinds = Kinds.new(body, Zr::Hir::Hints.new(body))
    found = {}
    each_node(body) do |node|
      next unless operator?(node)

      found[node.line] ||= kinds.operands(node).map { |mask| LETTERS.fetch(mask) }.join(" ")
    end
    said = source.each_line.with_index(1).to_h { |line, number| [number, line[/# (\S \S)$/, 1]] }.compact

    assert_equal said, found.sort.to_h
  end

  def operator?(node)
    node.is_a?(Zr::Hir::IndexOpAssign) ||
      (node.is_a?(Zr::Hir::Send) && (Kinds::Reader::ARITHMETIC + Kinds::Reader::COMPARISONS + %i[-@]).include?(node.name))
  end

  # The locals of each def and block of `source` that are best kept as
  # doubles.
  def doubles(source)
    body = Zr::Hir.build(source, "kinds.rb").body
    kinds = Kinds.new(body, Zr::Hir::Hints.new(body))
    found = {}
    each_node(body) do |node|
      case node
      when Zr::Hir::Def then found[node.name] = kinds.doubles(node)
      when Zr::Hir::Block then found[:block] = kinds.doubles(node)
      end
    end
    found
  end

  def each_node(node, &)
    yield node
    Zr::Hir.each_child(node) { |child| each_node(child, &) }
  end
end
