# frozen_string_literal: true
# zr-test: runtime

require "test_helper"
require "open3"
require "zr/native/order"

# The list of the functions that programs enter first
# (lib/zr/native/startup_order.rb) names functions of the runtime. A name
# that the runtime no longer has costs only speed, so a change to the
# runtime does not have to write the list again. But a list with many
# such names does not do its work: `zr-dev gen startup_order` writes it.
class StartupOrderTest < Minitest::Test
  # A name in the object: Mach-O puts `_` in front of each.
  ROW = /\s[tT] _?(\S+)$/

  def test_the_runtime_has_most_of_the_listed_functions
    out, status = Open3.capture2("nm", "-p", Zr::Runtime.for(Zr::Target.default).object_path)
    assert_predicate status, :success?

    have = Zr::Native::Order.keys(out.scan(ROW).flatten.uniq).to_h { |key| [key, true] }
    listed = Zr::Native::StartupOrder::START.reject { |key| key.start_with?("zr_core_os_") }
    gone = listed.reject { |key| have[key] }

    assert_operator listed.size, :>, 1000
    assert_operator gone.size, :<, listed.size / 10, "not in the runtime: #{gone.first(20).join(" ")}"
  end
end
