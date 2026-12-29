# frozen_string_literal: true

require "test_helper"
require "zr/native/order"

# `Native::Order`: the functions that programs enter first come first in
# the runtime's object, and the data follows the functions.
class OrderTest < Minitest::Test
  Order = Zr::Native::Order
  Obj = Zr::Obj

  def test_a_key_has_no_number
    names = %w[zr_ary_new zr_core_array zr_core_array_def_5_first zr_core_array_body_2_Array zr_core_array_def_9_first]

    assert_equal %w[zr_ary_new zr_core_array zr_core_array_def_first zr_core_array_body_Array zr_core_array_def_first~2],
                 Order.keys(names)
  end

  # A block's number is greater than its owner's, and an object holds the
  # inner functions first.
  def test_a_block_is_named_after_the_def_before_it
    names = %w[zr_core_array_blk_7 zr_core_array_blk_6 zr_core_array_def_5_first zr_core_array_blk_9 zr_core_array_def_8_last
               zr_core_hash_blk_1]

    assert_equal %w[zr_core_array_def_first/2 zr_core_array_def_first/1 zr_core_array_def_first zr_core_array_def_last/1
                    zr_core_array_def_last zr_core_hash/1], Order.keys(names)
  end

  def test_listed_functions_come_first_in_the_order_of_the_list
    all = %w[zr_a zr_core_x_def_3_b zr_c zr_core_x_blk_4 zr_d].map { |name| code(name) }
    first = %w[zr_d zr_gone zr_core_x_def_b/1 zr_core_x_def_b]

    assert_equal %w[zr_d zr_core_x_blk_4 zr_core_x_def_3_b zr_a zr_c], Order.functions(all, first).map(&:name)
  end

  # `row` points to `text`, and two functions refer to `cell`.
  def test_data_comes_in_the_order_of_the_first_reference
    functions = [code("f", "cell", "row"), code("g", "last", "cell")]
    data = [datum("free"), datum("last"), datum("text"), datum("row", "text", "row"), datum("cell")]

    assert_equal %w[cell row text last free], Order.data(functions, data).map(&:name)
  end

  def test_the_unit_keeps_each_item
    unit = Obj::Unit.new
    unit.functions << code("a", "one") << code("b", "two")
    unit.data << datum("one") << datum("two") << datum("three")
    Order.arrange(unit, %w[b])

    assert_equal %w[b a], unit.functions.map(&:name)
    assert_equal %w[two one three], unit.data.map(&:name)
  end

  private

  def code(name, *symbols) = Obj::Code.new(name, "", relocs: relocs(symbols))
  def datum(name, *symbols) = Obj::Datum.new(name, :data, "", relocs: relocs(symbols))
  def relocs(symbols) = symbols.map { |symbol| Obj::Reloc.new(0, :abs64, symbol) }
end
