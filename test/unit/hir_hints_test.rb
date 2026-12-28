# frozen_string_literal: true

require "test_helper"
require "open3"
require "rbconfig"
require_relative "../../lib/zr/lower"

# `Hir::Hints` guesses what a call finds from the names that the unit
# defines, and `INTEGER_NAMES` has the names that a small Integer answers.
class HirHintsTest < Minitest::Test
  NAMES = Zr::Lower::Function::Sends::INTEGER_NAMES

  def test_a_def_and_an_accessor
    hints = hints(<<~RUBY)
      class Point
        attr_reader :x, :y
        attr_accessor :name
        attr_writer :size
        def norm = x * x
      end
    RUBY

    %i[x y name name= size=].each { |name| assert_equal :accessor, hints.callee(name), name }
    assert_equal :def, hints.callee(:norm)
    assert_nil hints.callee(:size)
    assert_nil hints.callee(:x=)
    assert_nil hints.callee(:other)
  end

  # A name that is both says nothing: each class has its own.
  def test_a_name_with_two_kinds
    hints = hints("class A; attr_reader :x; end\nclass B; def x = 1; end")

    assert_nil hints.callee(:x)
  end

  def test_the_members_of_a_struct_and_a_data
    hints = hints("Pair = Struct.new(:left, :right)\nPlace = Data.define(:row)\nOther = Table.new(:column)")

    %i[left right left= right= row].each { |name| assert_equal :accessor, hints.callee(name), name }
    assert_nil hints.callee(:row=)
    assert_nil hints.callee(:column)
  end

  def test_the_methods_of_an_integer
    hints = hints(<<~RUBY)
      class Integer; def fact = self < 2 ? 1 : self * pred.fact; end
      module Comparable; def between_them = 1; end
      module Wide; refine(Integer) { def wide = 1 }; refine(String) { def narrow = 1 }; end
      class Integer; class << self; def made = 1; end; end
      class Other; def of_other = 1; end
      def of_the_program = 1
    RUBY

    assert(%i[fact between_them wide].all? { |name| hints.numeric?(name) })
    assert(%i[narrow made of_other of_the_program].none? { |name| hints.numeric?(name) })
  end

  # A site tests first for a small Integer when ruby's own Integer has the
  # name.
  def test_the_names_of_an_integer_are_those_of_ruby
    skip "this ruby is not the one that zr follows" unless Zr.pinned_ruby?

    names, status = Open3.capture2({ "RUBYOPT" => nil }, RbConfig.ruby, "--disable-gems", "-e", "puts Integer.public_instance_methods")

    assert_predicate status, :success?
    assert_equal names.split.sort, NAMES.map(&:to_s).sort
  end

  private

  def hints(source) = Zr::Hir::Hints.new(Zr::Hir.build(source, "hints.rb").body)
end
