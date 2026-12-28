# frozen_string_literal: true

require "test_helper"
require_relative "../../lib/zr/hir"
require_relative "../../lib/zr/lower/literals"

# `Lower::Literals` cuts a long Array or Hash literal where ruby's compiler
# cuts it. So each test compares its parts with the instructions of ruby.
class LiteralsTest < Minitest::Test
  Literals = Zr::Lower::Literals

  # `x` is a call, `1` a literal.
  SHAPES = [
    "x" * 3, "1" * 3, "x1", "1x", ("x" * 256), ("x" * 257), ("x" * 700), ("1" * 63) + "x", ("1" * 64) + "x", ("1" * 65) + "x",
    "x" + ("1" * 63), "x" + ("1" * 64), "x" + ("1" * 65), "x" + ("1" * 64) + "x", "x" + ("1" * 63) + "x", ("x" * 200) + ("1" * 63) + ("x" * 40),
    ("x" * 200) + ("1" * 80) + ("x" * 300), ("1" * 300) + ("x" * 300) + ("1" * 300), ("x1" * 200), ("1" * 70) + "x" + ("1" * 70) + "x",
    ("x" * 10) + ("1" * 2100) + "x", ("x" * 10) + ("1" * 2047) + "x", ("1" * 5) + ("x" * 130) + ("1" * 2048) + "xx"
  ].freeze

  def nodes(shape, each)
    line = 1
    shape.chars.flat_map do |c|
      Array.new(each) { |k| c == "x" && k == each - 1 ? Zr::Hir::Send.of(nil, :x, [], line) : Zr::Hir::Literal.new(1, line) }
    end
  end

  # The instructions of the literal, without the ones of its values.
  def instructions(source)
    RubyVM::InstructionSequence.compile(source).to_a.last.grep(Array)
  end

  # `parts` has as many values in each part as ruby (`[literals?, values]`),
  # and a part that is one literal for ruby is a table.
  def assert_parts(expected, parts, shape)
    assert_equal expected.map(&:last), parts.map(&:size), shape
    expected.zip(parts) { |(fixed, _), part| assert Literals.table?(part), shape if fixed }
  end

  def test_an_array_goes_in_as_ruby_puts_it_in
    SHAPES.each do |shape|
      parts = [] #: Array[untyped]
      held = nil
      instructions("[#{shape.gsub("x", "x,").gsub("1", "1,")}]").each do |op, n, *|
        case op
        when :duparray then parts << [true, n.size]
        when :newarray, :pushtoarray then parts << [false, n]
        when :putobject then held = n
        when :concattoarray then parts << [true, held.size]
        end
      end
      assert_parts parts, Literals.array_parts(nodes(shape, 1)), shape
    end
  end

  # A short Hash is one part here, also when it starts with literals: no
  # program can see that ruby puts those in first.
  def test_a_hash_goes_in_as_ruby_puts_it_in
    SHAPES.each do |shape|
      parts = [] #: Array[untyped]
      instructions("{#{shape.each_char.with_index.map { |c, i| "#{i} => #{c}," }.join}}").each do |op, n, *|
        case op
        when :duphash then parts << [true, n.size * 2]
        when :putobject then parts << [true, n.size * 2] if n.is_a?(Hash)
        when :newhash then parts << [false, n]
        when :send, :opt_send_without_block then parts << [false, n[:orig_argc] - 1] if n[:mid].match?(/\Acore#hash_merge.*_ptr\z/)
        end
      end
      expected = shape.size <= 128 && parts.size > 1 ? [[false, shape.size * 2]] : parts
      assert_parts expected, Literals.hash_parts(nodes(shape, 2)), shape
    end
  end

  def test_a_table_has_only_values_that_fit_in_a_word
    literal = ->(value, chilled = nil) { Literals.table?([Zr::Hir::Literal.new(value, 1, chilled)]) }
    [0, -1, 2**62 - 1, -(2**62), 1.5, 0.0, 1e-70, :a, nil, true, false, "", "a" * 8191].each { |v| assert literal.call(v), v.inspect }
    [2**62, -(2**62) - 1, 1e300, -0.0, 5e-324, Float::NAN, "a" * 8192].each { |v| refute literal.call(v), v.inspect[0, 40] }
    assert literal.call("a", true)
    refute literal.call("a", :debug)
    refute Literals.table?([])

    frozen = ->(shared) { Literals.table?([Zr::Hir::FrozenString.new("a", 1, shared)]) }
    assert frozen.call(true)
    [nil, false, :debug, :uminus].each { |shared| refute frozen.call(shared), shared.inspect }
  end

  # Whether ruby keeps the double `v` in a word: then it is one object.
  def test_the_doubles_of_a_table_are_the_flonums_of_ruby
    random = Random.new(5)
    values = Array.new(4000) { random.bytes(8).unpack1("E") } #: Array[Float]
    values += [1.72723e-77, 1.7272337110188893e-77, 1.1579208923731620e+77, 1.157920892373162e+77, 0.0, -0.0]
    values.each do |v|
      flonum = (v.object_id & 3) == 2 || v.object_id == -0x7ffffffffffffffe
      assert_equal flonum, Literals.flonum?(v), v.to_s
    end
  end
end
