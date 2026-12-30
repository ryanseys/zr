# frozen_string_literal: true

require "test_helper"
require "open3"
require_relative "../../lib/zr/hir"
require_relative "../../lib/zr/cli/refusals"

# The report of a script that does not parse: the warnings before it, and
# the libraries that its program carries.
#
# syntax_suggest's api takes Ruby::Prism, and the prism gem on a ruby that
# has none. To show an error, a program takes the gem, which eval support
# has compiled: no program then compiles Ruby::Prism for one message.
class SyntaxReportTest < Minitest::Test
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

  # The search of syntax_suggest is 30 files to compile. ruby has none of
  # it without gems, and nor does the program.
  def test_a_report_without_gems_carries_no_syntax_suggest
    error = SyntaxError.new("bad.rb:1: syntax error found")

    assert_includes Zr::CLI::Refusals.syntax_error_program("bad.rb", error, ""), "syntax_suggest/api"
    refute_includes Zr::CLI::Refusals.syntax_error_program("bad.rb", error, "", gems: false), "syntax_suggest"
  end

  # The parse of a program warns at the program's level, with a report
  # after it, as ruby's does.
  def test_the_warnings_before_a_report_are_ruby_s_at_each_level
    source = "p 1 if 1; p :a=>1, :a=>2; p("
    counts = { "-W0" => nil, "-W1" => false, "-W2" => true }.map do |switch, verbose|
      _, err, = Open3.capture3(Zr::ChildRuby::UNBUNDLED, RbConfig.ruby, switch, "-c", "-e", source)
      warnings = err.lines.grep(/ warning: /)

      assert_equal warnings.join, Zr::CLI::Refusals.syntax_warnings("-e", source, Zr::Hir::Switches.new(verbose: verbose)), switch
      warnings.size
    end

    assert_equal [0, 1, 2], counts
  end

  def test_a_script_that_parses_has_no_report_and_no_warnings_of_one
    assert_nil Zr::CLI::Refusals.syntax_warnings("-e", "p 1 if 1", Zr::Hir::Switches.new(verbose: true))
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
