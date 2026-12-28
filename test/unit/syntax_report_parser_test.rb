# frozen_string_literal: true

require "test_helper"
require_relative "../../lib/zr/hir"
require_relative "../../lib/zr/cli/refusals"

# syntax_suggest's api takes Ruby::Prism, and the prism gem on a ruby that
# has none. To show an error, a program takes the gem, which eval support
# has compiled: no program then compiles Ruby::Prism for one message.
class SyntaxReportParserTest < Minitest::Test
  Loader = Zr::Hir::Build::Loader
  API = File.join(Zr::Library::Roots.pure, "syntax_suggest/api.rb")

  def test_the_report_of_a_script_that_does_not_parse_takes_the_gem
    refute ruby_prism?(Loader.new([]).tap(&:reports!))
  end

  def test_an_api_that_is_compiled_at_run_time_takes_the_gem
    refute ruby_prism?(Loader.new([], eval: true))
  end

  def test_a_program_that_requires_the_api_gets_ruby_prism
    assert ruby_prism?(Loader.new([]))
  end

  def test_another_file_of_a_report_gets_ruby_prism
    assert ruby_prism?(Loader.new([]).tap(&:reports!), "/app/main.rb")
  end

  def test_the_program_of_a_report_says_that_it_is_one
    program = Zr::CLI::Refusals.syntax_error_program("bad.rb", SyntaxError.new("bad.rb:1: syntax error found"), "")

    assert program.start_with?(Loader::REPORT)
  end

  # The part of the api that chooses.
  def test_the_api_asks_for_ruby_prism_by_name
    assert_includes File.read(API), "if defined?(Ruby::Prism)\n    Prism = Ruby::Prism\n"
  end

  private

  # Whether the choice of the api, built by `loader` as the file `path`,
  # includes Ruby::Prism and can take it.
  def ruby_prism?(loader, path = API)
    unit = loader.unit(path, "if defined?(Ruby::Prism)\n  Ruby::Prism\nend\n")
    choice = unit.body.is_a?(Zr::Hir::Seq) ? unit.body.stmts.first : unit.body
    asked = choice.cond.is_a?(Zr::Hir::Defined)

    assert_equal asked, loader.ruby_prisms?
    asked
  end
end
