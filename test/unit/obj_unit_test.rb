# frozen_string_literal: true

require "test_helper"
require "zr/obj/model"

# `Obj::Unit#items`: the order in which an object writer lays out a unit.
class ObjUnitTest < Minitest::Test
  Unit = Zr::Obj::Unit

  def test_functions_come_first_and_zeroed_items_last
    unit = Unit.new.datum("zero", :bss, 8).datum("text", :text_const, "a").function("f", "").datum("words", :data, "b")

    assert_equal %w[f text words zero], names(unit)
    assert_equal %i[function text_const data bss], unit.items.map(&:first)
  end

  # Two cells of a cache line with a word between them would lose 56 bytes.
  def test_the_most_aligned_zeroed_items_come_first
    unit = Unit.new.datum("word", :bss, 8, align: 8).datum("line", :bss, 64, align: 64)
               .datum("word_2", :bss, 8, align: 8).datum("line_2", :bss, 128, align: 64)

    assert_equal %w[line line_2 word word_2], names(unit)
  end

  private

  def names(unit) = unit.items.map { |_, item| item.name }
end
