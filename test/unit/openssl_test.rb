# frozen_string_literal: true
# zr-test: runtime
# zr-test: on macho

require "test_helper"
require_relative "../support/harness/requirements"

# `require "openssl"` opens the host's libssl 3 when the program runs.
# When the library is not there, it raises LoadError with a message that
# gives each path it tried. ruby links its OpenSSL in, so no corpus
# recording can contain this output. The program loads the part of the
# port that opens the library: the whole port took 45 s to compile, and
# cli/stdlib/openssl/openssl_digest.rb runs it.
class OpenSSLTest < Minitest::Test
  PROGRAM = <<~RUBY
    require "openssl/ossl/native"
    require "openssl/ossl/library"
    module OpenSSL
      Lib.load
      puts Lib.path
    rescue LoadError => e
      puts "LoadError: \#{e.message}"
    end
  RUBY

  def test_the_host_library_opens_as_the_program_runs
    Dir.mktmpdir("zr-openssl-") do |dir|
      bin = File.join(dir, "opens")
      assert_nil Zr::Native::Build.program(Zr::Program.build(PROGRAM, File.join(dir, "opens.rb")), bin, work: dir)

      assert_equal "LoadError: OpenSSL 3 was not found; set OPENSSL_DIR to its prefix. " \
                   "Looked for: /nonexistent/lib/libssl.3.dylib (no such file)\n", run_binary(bin, "/nonexistent")
      skip "libssl 3 is not installed" unless Zr::Harness::Requirements.macos_libssl?

      assert_match(%r{\A/.*/libssl\.3\.dylib\n\z}, run_binary(bin, nil))
    end
  end

  private

  def run_binary(bin, prefix)
    out, status = Open3.capture2e({ "OPENSSL_DIR" => prefix }, bin)
    assert_predicate status, :success?, out
    out
  end
end
