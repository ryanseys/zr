# frozen_string_literal: true
# zr-test: runtime once

require "test_helper"
require "tmpdir"
require "zr/native/build"

# The core cache takes each core file that did not change from an entry of
# an earlier build, and lowers the others. The runtime object must be the
# same, byte for byte, as a build that lowers every file.
class CoreCacheTest < Minitest::Test
  # A part of the runtime, so that the test takes seconds: the kernel's
  # smallest functions (the leaves that a core file inlines are among
  # them), a few core files in the order that they load, and a small gem
  # prelude. The whole runtime, built three times, took minutes.
  FUNCTIONS = 1000
  FILES = %w[comparable struct symbol float monitor].map { |name| File.join(Zr::Paths::RUNTIME, "core/#{name}.rb") }.freeze
  PRELUDE = <<~RUBY
    module Gem
      VERSION = "4"
      def self.version(name) = [name, VERSION].max
    end
  RUBY
  # The first file, so a name that the edit adds moves the ids of the
  # names in each file after it.
  EDITED = FILES.first

  def setup
    skip "a native link on this host only" unless Zr::Target.default.link
    @target = Zr::Target.default
    # Its own runtime: `Native::Build.lower` releases the IR of the
    # process's `Zr::Runtime.for`. The kernel comes from its cache.
    @kernel = Zr::Runtime.new(@target).unit
    @functions = Marshal.dump(@kernel.functions.min_by(FUNCTIONS) { |f| f.blocks.sum { |b| b.insts.size } })
    @prelude = Zr::Hir.build(PRELUDE, "<internal:gem_prelude>", Zr::BuildOptions.new(target: @target), program: false)
    @work = Dir.mktmpdir("zr-core-cache-")
  end

  def teardown
    Zr::Session.current.forget(:cache)
    FileUtils.rm_rf(@work) if @work
  end

  # A runtime of the part above, with the file EDITED given `extra` at its
  # end. A build inlines the kernel in place, so each has its own copy.
  def runtime(extra)
    kernel = @kernel.dup
    functions = Marshal.load(@functions)
    kernel.define_singleton_method(:functions) { functions }
    Zr::Runtime.new(@target).tap do |runtime|
      runtime.sources[EDITED] = File.read(EDITED) + extra
      runtime.define_singleton_method(:unit) { kernel }
      # The digest reads the files on disk, which the edit leaves as they
      # are: without its own digest, the edited build found the first
      # build's object in the cache, and the test compared that one.
      runtime.define_singleton_method(:digest) { Digest::SHA256.hexdigest(extra) }
    end
  end

  # Builds the runtime object in the cache `dir`, and returns its bytes
  # and the files that the core cache lowered.
  def object(dir, extra, code_cache:)
    Zr::Config.with(ZR_CODE_CACHE: code_cache ? "1" : "0") do
      Zr::Session.current.set(:cache, dir)
      File.binread(Zr::Native::Build.runtime_object(runtime(extra)))
    ensure
      Zr::Session.current.forget(:cache)
    end
  end

  def test_an_edit_takes_the_other_files_from_entries_and_gives_the_same_object
    stub_method(Zr::RuntimeSources.for(@target), :core_files, FILES) do
      stub_method(Zr::Runtime, :gem_prelude, @prelude) do
        kept = File.join(@work, "kept")
        first = object(kept, "", code_cache: true) # writes the entries
        edited = "\nmodule Comparable\n  def __core_cache_probe = 1\nend\n"
        cached = object(kept, edited, code_cache: true)
        full = object(File.join(@work, "full"), edited, code_cache: false)

        refute_equal first, cached, "the edit is not in the object"
        assert_equal full.bytesize, cached.bytesize
        assert_equal full, cached, "the object from the core cache differs from a full build"
      end
    end
  end
end
