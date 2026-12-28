# frozen_string_literal: true

require "test_helper"
require_relative "../../lib/zr/hir"
require "stringio"

# Tests a pattern that the regexp engine does not compile.
#
# Prism reads each regexp literal as it parses the file, and most invalid
# patterns are its syntax errors, wherever they are. What it lets pass
# (an unknown property, a look-behind with no fixed length) ruby reads
# when it compiles the code around the literal. zr checks those patterns
# with the host's engine and raises `Hir::Invalid`. A build reports it as
# a refusal with the line. A program that compiles the pattern while it
# runs gets the SyntaxError that ruby raises.
#
# Each message is the one that the host ruby gives for the same pattern.
class InvalidRegexpTest < Minitest::Test
  Hir = Zr::Hir

  def test_invalid_pattern_error_gives_its_line
    error = assert_raises(Hir::Invalid) { build("p 1\np(/(?<=a+)/)\n") }

    assert_equal "pattern.rb:2: #{ruby_message("(?<=a+)")}", error.message
  end

  def test_an_unknown_property_gives_ruby_message
    error = assert_raises(Hir::Invalid) { build("p(/\\p{Nope}/)\n") }

    assert_equal "pattern.rb:1: #{ruby_message("\\p{Nope}")}", error.message
  end

  # The parser reads a pattern whether or not anything takes its value,
  # so this is no program at all, and zr gives ruby's own report.
  def test_a_pattern_that_the_parser_refuses_is_a_syntax_error_everywhere
    ["p(/a{2,1}/)\n", "/a{2,1}/\nputs 1\n", "if false then /a{2,1}/ end\n"].each do |source|
      ours = assert_raises(SyntaxError) { build(source) }
      rubys = assert_raises(SyntaxError) { RubyVM::InstructionSequence.compile(source, "pattern.rb", "pattern.rb") }

      assert_equal rubys.message.b, ours.message.b
    end
  end

  # `Hir::Invalid` is a refusal, so a build gives the refusal exit status
  # and the line.
  def test_it_is_a_refusal_as_well
    assert_operator Hir::Invalid, :<, Hir::Refused
  end

  # ruby also warns about a pattern in an eval, on the program's stderr,
  # with or without `-w`. Eval support compiles inside the program, so
  # it lets the engine write the warning there. It does not take
  # $stderr and $VERBOSE from all threads of the program.
  def test_run_time_compile_warning_goes_to_stderr
    program = nil
    said = capturing_stderr { program = build("p(/(?:a?)*b/)\n") }

    assert_includes said, "nested repeat operator"
    assert_empty program.warnings
  end

  # ruby's compiler writes no code for an expression whose value is not
  # used, so it never reads a regexp there. The same pattern is a
  # SyntaxError when it is the value of a scope. Each program below was
  # checked against ruby, and each one runs.
  def test_a_pattern_nothing_takes_the_value_of_is_never_read
    [
      "puts 1\n/(?<=a+)/\nputs 2\n",                   # before the last statement
      "def m\n  /(?<=a+)/\n  1\nend\n",                # of a method's body
      "[1].each { /(?<=a+)/; 1 }\n",                   # of a block's
      "class K\n  /(?<=a+)/\n  1\nend\n",              # of a class body's
      "while false do /(?<=a+)/ end\n",                # a loop returns nil
      "true && /(?<=a+)/\nputs 1\n",                   # the right of a pair
      "if true then /(?<=a+)/ end\nputs 1\n",          # a branch, where the if is
      "puts 1\n(/(?<=a+)/)\nputs 2\n",                 # inside parentheses
      "puts 1\nbegin\n  /(?<=a+)/\nend\nputs 2\n",     # a protected region's body
      "puts 1\nbegin\n 2\nrescue\n 3\nelse\n /(?<=a+)/\nend\nputs 2\n",
      "puts 1\ncase 1\nwhen 1 then /(?<=a+)/\nend\nputs 2\n",
      "puts 1\ncase 9\nwhen 1 then 2\nelse /(?<=a+)/\nend\nputs 2\n",
      "puts 1\ncase [1]\nin [x] then /(?<=a+)/\nend\nputs 2\n",
      "begin\n 2\nensure\n /(?<=a+)/\nend\n"           # an ensure returns no value
    ].each { |source| build(source) }
  end

  # ruby reads the pattern in these cases, although they look similar.
  # A `rescue` body gives the value of the region. A `for` body is a
  # block, and its last expression is the value of the block.
  def test_a_pattern_ruby_still_reads_is_still_refused
    assert_raises(Hir::Invalid) { build("puts 1\nbegin\n raise 1\nrescue\n /(?<=a+)/\nend\nputs 2\n") }
    assert_raises(Hir::Invalid) { build("for i in [1] do /(?<=a+)/ end\nputs 1\n") }
    assert_raises(Hir::Invalid) { build("p(case 1\nwhen 1 then /(?<=a+)/\nend)\n") }
  end

  # A literal condition selects its branch at build time, and ruby writes
  # no code for the other branch. If the program computes the condition,
  # ruby reads both branches.
  def test_pattern_in_unchosen_literal_branch_is_not_read
    ["if false then /(?<=a+)/ end\n", "if nil then /(?<=a+)/ end\n", "unless true then /(?<=a+)/ end\n",
     "if true then 1 else /(?<=a+)/ end\n"].each { |source| build(source) }

    assert_raises(Hir::Invalid) { build("if 1 == 2 then /(?<=a+)/ end\n") }
    assert_raises(Hir::Invalid) { build("unless false then /(?<=a+)/ end\n") }
  end

  private

  # Returns the HIR of `source`, built as eval support builds it: with no
  # eval support linked in, and the loader in the run-time compile mode.
  def build(source) = Zr::Hir.build(source, "pattern.rb", program: false)

  # The message of the RegexpError that ruby raises for `pattern`.
  def ruby_message(pattern)
    Regexp.new(pattern)
    flunk "ruby compiles /#{pattern}/"
  rescue RegexpError => e
    e.message
  end

  def capturing_stderr
    said = StringIO.new
    stderr, $stderr = $stderr, said
    yield
    said.string
  ensure
    $stderr = stderr
  end
end
