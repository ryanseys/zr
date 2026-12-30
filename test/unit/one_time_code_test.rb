# frozen_string_literal: true
# zr-test: runtime once

require "test_helper"
require_relative "../../lib/zr/native/build"

# The top level of a program and a class body run one time. A site there
# only calls the kernel (`Sends#one_time?`): it has no cell and no test of
# the gates. A site in a loop, or in a def, has them.
class OneTimeCodeTest < Minitest::Test
  STATEMENTS = <<~RUBY
    a = [3, 4]
    b = a[0] + 1
    b = b.to_s if b < 9
    @c = Struct.new(:d).new(b)
    puts "\#{@c.d} \#{Math.sqrt(16)}", "x".freeze
    case @c
    when String, Symbol, Array, Hash, Float, Integer, Struct then p 1
    end
  RUBY

  def test_code_that_runs_one_time_only_calls_the_kernel
    assert_empty site_work(STATEMENTS, "zr_toplevel")
    assert_empty site_work("class A\n#{STATEMENTS}end\n", /\Azr_toplevel_body_\d+_A\z/)
  end

  def test_a_loop_and_a_def_do_the_work_at_the_site
    everything = %i[cell gates]

    assert_equal everything, site_work("while $x\n#{STATEMENTS}end\n", "zr_toplevel")
    assert_equal everything, site_work("def go\n#{STATEMENTS}end\n", /\Azr_toplevel_def_\d+_go\z/)
  end

  private

  # What the function `name` of the program `source` does itself: reads
  # the words of a site's cell, or tests the gates.
  def site_work(source, name)
    function = Zr::Program.build(source, "once.rb").functions.find { |f| name === f.name }
    function.blocks.flat_map(&:insts).filter_map { |i| { gates: :gates, load: (:cell if i.region == :sites) }[i.op] }.uniq.sort
  end
end
