# frozen_string_literal: true

require "test_helper"
require_relative "../../lib/zr/native/resident"

# `Native::Resident`: the resident size of a process, from the system
# (proc_pidinfo on macOS, /proc on Linux), with no `ps` child, which a
# BusyBox `ps` (Alpine) cannot answer by pid.
class ResidentTest < Minitest::Test
  Resident = Zr::Native::Resident

  def test_this_process_holds_some_megabytes
    bytes = Resident.bytes_of(Process.pid)
    skip "this system gives no resident size" unless bytes

    assert_operator bytes, :>, 1 << 20
    # A second reading, a moment later, may differ by a little.
    assert_in_delta bytes / (1 << 20), Resident.of(Process.pid), 4
  end

  # A child has its parent's pages in its resident size from the start,
  # so a page that it copies does not make that size grow. The limit on a
  # worker's growth must see the copies.
  def test_a_forked_process_is_charged_for_the_pages_that_it_copies
    skip "this system gives no memory for a process" unless Resident.charged_to(Process.pid) && Process.respond_to?(:fork)

    text = "x" * (64 << 20)
    r, w = IO.pipe
    pid = fork do
      r.close
      began = Resident.charged_to(Process.pid)
      text.setbyte(0, 1)
      (0...text.bytesize).step(4096) { |at| text.setbyte(at, 2) }
      w.write([Resident.charged_to(Process.pid) - began].pack("q"))
      w.close
      exit!(0)
    end
    w.close
    grown = r.read.unpack1("q")
    Process.wait(pid)

    assert_operator grown, :>=, 60 << 20
    assert_operator grown, :<, 200 << 20
  end

  def test_a_process_that_is_gone_has_no_size
    pid = Process.spawn(RbConfig.ruby, "-e", "")
    Process.wait(pid)

    assert_nil Resident.bytes_of(pid)
  end
end
