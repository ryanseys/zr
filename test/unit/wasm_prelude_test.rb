# frozen_string_literal: true

require "test_helper"
require_relative "../../lib/zr/load_tables"
require_relative "../../lib/zr/native/build"
require_relative "../../lib/zr/symbol_numbering"

# A program for wasm extends a prelude: the runtime, emitted once for all
# programs. The prelude's code has the address of each data object that a
# program defines for it (`Codegen#promise`), so these objects must have
# the same places in every program, though the table of the symbol names
# has another size in each.
#
# This needs no wasmtime and no runtime, so each pull request runs it.
class WasmPreludeTest < Minitest::Test
  Program = Struct.new(:runtime, :functions, :data)
  Runtime = Struct.new(:wants)

  def test_the_data_of_a_small_and_of_a_large_program_fit_one_prelude
    small, large = [%w[a], %w[a b c d e]].map { |names| program(names) }
    prelude = Zr::Backend::Wasm.prelude([], [], pending: Zr::Native::Build.pending_for(small))

    assert_equal Zr::Native::Build.pending_for(small), Zr::Native::Build.pending_for(large)
    [small, large].each do |program|
      assert_operator Zr::Backend::Wasm.emit(program.functions, program.data, prelude: prelude).bytesize, :>, 0
    end
  end

  def test_two_tables_are_refused
    program = program(%w[a b])
    program.data << Zr::Obj::Datum.new("zr_other_table", :bss, 24, linkage: :export)
    program.runtime.wants[:data] << "zr_other_table"

    refusal = assert_raises(Zr::Backend::Refused) { Zr::Native::Build.pending_for(program) }
    assert_equal "a wasm prelude has a place for one table: zr_other_table, zr_symbol_names", refusal.message
  end

  private

  # A program with these symbols, in whose runtime all the objects that a
  # program defines for one are read.
  def program(names)
    data = Zr::SymbolNumbering.names_table(Zr::Machine::Symbols.new(names)) + Zr::LoadTables.new(target: Zr::Target::WASM32_WASI).data
    wants = data.filter_map { |d| d.name if d.linkage == :export }.sort
    main = Zr::IR::Function.new("main", %w[i32 i64], "i32")
    main.ret(main.iconst("i32", 0))
    Program.new(Runtime.new({ functions: [], data: wants }), [main], data)
  end
end
