# frozen_string_literal: true
# zr-test: on elf

require "test_helper"
require_relative "../../lib/zr/native/link/static"

# The static link of a musl binary: the result starts with no dynamic
# loader, whatever the C compiler and the linker of the host write.
class LinkStaticTest < Minitest::Test
  Static = Zr::Native::Link::Static

  # A program with no C library, which exits 7.
  START = <<~C
    void _start(void) {
    #ifdef __aarch64__
      __asm__ volatile ("mov x8, #94; mov x0, #7; svc #0");
    #else
      __asm__ volatile ("mov $231, %eax; mov $7, %edi; syscall");
    #endif
    }
  C

  def setup
    @dir = Dir.mktmpdir("zr-static-")
  end

  def teardown
    FileUtils.rm_rf(@dir)
  end

  # Puts a `cc` first on PATH that names a dynamic loader in each link, as
  # musl's wrapper (`musl-gcc`) does, with the linker of `flag`.
  def with_wrapper(flag)
    cc = File.join(@dir, "cc")
    File.write(cc, <<~SH)
      #!/bin/sh
      exec #{Zr::Target.which("cc")} "$@" -nostdlib -Wl,-dynamic-linker,/no/loader #{flag}
    SH
    File.chmod(0o755, cc)
    with_env("PATH" => "#{@dir}:#{ENV.fetch("PATH")}", "CC" => cc) { yield }
  end

  def test_a_static_binary_starts_without_the_loader_that_the_compiler_names
    host = Zr::Target.host_triple
    skip "needs a Linux host with cc" unless host.include?("-linux") && Zr::Target.tool?("cc")
    target = Zr::Target.fetch("#{host[/\A[^-]+/]}-linux-musl")

    source = File.join(@dir, "start.c")
    File.write(source, START)
    object = File.join(@dir, "start.o")
    system("cc", "-c", source, "-o", object, exception: true)
    # The linker that zr selects (mold when it is there), then each other one.
    others = %w[bfd gold lld].filter_map { |name| "-fuse-ld=#{name}" if Zr::Target.tool?("ld.#{name}") }
    ["", *others].each do |flag|
      out = File.join(@dir, "start#{flag}")
      with_wrapper(flag) do
        assert_nil Static.link(Zr::Obj::Unit.new, out, work: @dir, objects: [object], strip: true, linker: "auto", target: target)
      end
      assert_equal 7, Process.wait2(spawn(out)).last.exitstatus, "linked with #{flag.empty? ? "zr's choice" : flag}"
    end
  end

  # The bytes of an ELF-64 file with program headers of `types`: of its
  # header, only e_phoff, e_phentsize and e_phnum.
  def elf(types)
    header = ["", 64, 56, types.size].pack("a32Q<@54S<2").ljust(64, "\0")
    header + types.map { |type| [type, 4, 0x238].pack("L<2Q<").ljust(56, "\1") }.join + "/lib/ld-musl-x86_64.so.1\0"
  end

  def test_only_the_header_of_the_loader_changes
    path = File.join(@dir, "binary")
    File.binwrite(path, elf([6, 3, 1, 1]))
    Static.drop_loader(path)
    assert_equal elf([6, 0, 1, 1]), File.binread(path)
  end
end
