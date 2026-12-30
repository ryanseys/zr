# frozen_string_literal: true

require "test_helper"
require_relative "../../lib/zr/native/link/dynamic"

# The dynamic link of a glibc binary: its flags, and the list of C API
# names that its dynamic symbol table exports to C extensions.
class LinkDynamicTest < Minitest::Test
  Dynamic = Zr::Native::Link::Dynamic

  def test_the_export_list_is_the_sorted_c_api
    list = Dynamic.exports
    names = list.scan(/^  (\S+);$/).flatten
    assert list.start_with?("{\n")
    assert list.end_with?("};\n")
    assert_includes names, "rb_define_method"
    assert_includes names, "rb_cObject"
    assert_equal names.sort, names
    assert_equal Zr::Ext::CApi.names.size, names.size
  end

  def test_the_link_is_a_fixed_address_executable_bound_at_start
    assert_includes Dynamic::FLAGS, "-no-pie"
    assert_includes Dynamic::FLAGS, "-Wl,-z,now"
    assert_includes Dynamic::FLAGS, "-Wl,--build-id=none"
    refute_includes Dynamic::FLAGS, "-static"
    assert_equal ["-lm", "-lcrypt"], Dynamic::LIBRARIES
  end

  # mold (CI installs it) or lld when it is on PATH, else the cc's own ld.
  # A cross gcc finds only a linker with its own prefix.
  def test_an_elf_link_takes_the_first_fast_linker_on_path
    cross = Zr::Target.all.find { |target| target.libc == :glibc && !target.native? }
    Dir.mktmpdir("zr-linkers-") do |dir|
      mold, lld, gcc, own = ["mold", "ld.lld", "#{cross.triple}-gcc", "#{cross.triple}-ld.lld"].map do |tool|
        File.join(dir, "for-#{tool}").tap do |bin|
          Dir.mkdir(bin)
          File.write(File.join(bin, tool), "#!/bin/sh\n", perm: 0o755)
        end
      end
      native = Zr::Target.default
      { [native, mold] => "mold", [native, lld] => "lld", [native, lld, mold] => "mold", [native, File.join(dir, "none")] => nil,
        [cross, gcc, lld, mold] => nil, [cross, gcc, mold, own] => "lld" }.each do |(target, *path), linker|
        with_env("PATH" => path.join(File::PATH_SEPARATOR)) do
          assert_equal [("-fuse-ld=#{linker}" if linker)].compact, Zr::Native::Toolchain.elf_linker_flags(target), path
        end
      end
    end
  end
end
