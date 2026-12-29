# frozen_string_literal: true

require "rbconfig"
require_relative "config"
require_relative "paths"

module Zr
  # The collector limits and YJIT for a compile that allocates much.
  #
  # A cold build lowers the kernel, the core and eval support: tens of
  # millions of objects. Ruby reads the collector's malloc limits only
  # at startup, so a process without them starts itself again with them
  # set (3.17 s against 3.47 s for the runtime's 4,733 functions), and
  # YJIT compiles the compiler's hot methods.
  #
  # A warm `zr run` of a small program allocates little. There YJIT costs
  # more than it gives (its own compiling added 0.1 s to a 0.39 s run),
  # and the limits give nothing (a program of json, optparse, set and erb
  # built in the same time without them), while a start again costs
  # 32 ms. So `exe/zr` waits (`later`): the first step of heavy work
  # (`heavy!`, the lowering of the kernel, the core or eval support)
  # starts zr again with the limits, and a process with them turns YJIT
  # on there. That step comes before the build directory exists and
  # before most of the work, so little runs twice. A large program's own
  # lowering only turns YJIT on (`restart: false`): its HIR (bundler:
  # 1.7 s) would be built twice. A test tier and the tools tune fully at
  # once (`now`). `ZR_TUNE=0` keeps ruby's limits and leaves YJIT off.
  #
  # One process has one tuning (`current`). The class methods are the
  # entry points of the callers.
  class GcTuning
    # @rbs @added: bool
    # @rbs @pending: bool
    # @rbs @restart: [String?, Array[String], Hash[String, String]]?

    # Ruby caps each malloc limit at its `_MAX` (32 MiB and 128 MiB unless
    # set), so each limit has its cap too, or the first collection takes
    # it back to 32 MiB. The passes and the wasm emitter grow large Hashes
    # and Strings, so most of their collections came from malloc: the plain
    # wasm prelude took 46 s with these limits, 51-53 s with a quarter of
    # them, for 5% more peak memory (3.07 GB, not 2.92 GB).
    #
    # The initial size of a heap is less than a page, because ruby 4.1.0
    # can abort while a heap is below it: "[BUG] cannot create a new page
    # after GC". A minor GC that frees no slot there neither grows the heap
    # nor asks for a major GC (gc_sweep_finish_heap in ruby's
    # gc/default/default.c). A heap with a page is then never below it. The
    # time of a build stays the same.
    GC_ENV = {
      "RUBY_GC_MALLOC_LIMIT" => "256000000", "RUBY_GC_MALLOC_LIMIT_MAX" => "256000000",
      "RUBY_GC_OLDMALLOC_LIMIT" => "512000000", "RUBY_GC_OLDMALLOC_LIMIT_MAX" => "512000000",
      "RUBY_GC_HEAP_INIT_BYTES" => "4096"
    }.freeze #: Hash[String, String]

    # Set with the limits when zr starts itself again, so that the new
    # process knows that the limits are zr's, not the user's.
    ADDED = "ZR_GC_ADDED"

    # The tuning of this process.
    #: () -> GcTuning
    def self.current = Session.current.memo(:gc_tuning) { new }

    #: (?String? script, ?Array[String] argv, ?env: Hash[String, String]) -> void
    def self.now(script = nil, argv = ARGV, env: {}) = current.now(script, argv, env: env)

    #: (String? script, ?Array[String] argv, ?env: Hash[String, String]) -> void
    def self.later(script, argv = ARGV, env: {}) = current.later(script, argv, env: env)

    #: (?restart: bool) -> void
    def self.heavy!(restart: true) = current.heavy!(restart: restart)

    #: () -> Hash[String, String?]
    def self.program_env = current.program_env

    #: () -> void
    def initialize
      # Whether the limits are zr's own: this process started again with them.
      @added = false
      # Whether the first `heavy!` turns YJIT on.
      @pending = false
      # The script, arguments and environment for a start again, or nil.
      @restart = nil
    end

    # Tunes this process now. With a `script`, a process without the limits
    # starts `script` again with them and with `env`; without one (a rake
    # task), the limits go only to the child processes.
    #: (?String? script, ?Array[String] argv, ?env: Hash[String, String]) -> void
    def now(script = nil, argv = ARGV, env: {})
      limits(script, argv, env)
      yjit
    end

    # Tunes at the first `heavy!`: starts `script` again with the limits
    # then, if this process does not have them, and turns YJIT on.
    #: (String? script, ?Array[String] argv, ?env: Hash[String, String]) -> void
    def later(script, argv = ARGV, env: {})
      @added ||= !ENV.delete(ADDED).nil?
      @pending = Config.current.tune?
      @restart = @pending && !limited? ? [script, argv.dup, env] : nil
    end

    # Called before heavy work: the lowering of the kernel, the core, eval
    # support or a large program. With `restart`, a process that `later`
    # left without the limits starts again with them, unless a build
    # directory is open (a start again would leave it behind).
    #: (?restart: bool) -> void
    def heavy!(restart: true)
      if restart && @restart && !Paths.tmpdir_open?
        script, argv, env = @restart #: [String, Array[String], Hash[String, String]]
        ENV.update(GC_ENV) { |_name, own, _zr| own }
        exec(env.merge(ADDED => "1"), RbConfig.ruby, script, *argv)
      end
      yjit if @pending
    end

    # The environment changes for a program that zr runs: without the
    # limits that zr set for itself, so the program sees the environment
    # that the user gave zr. A value that is not zr's is the user's.
    #: () -> Hash[String, String?]
    def program_env = @added ? GC_ENV.select { |name, value| ENV[name] == value }.transform_values { nil } : {}

    #: (String? script, Array[String] argv, Hash[String, String] env) -> void
    def limits(script, argv, env)
      @added ||= !ENV.delete(ADDED).nil?
      return unless Config.current.tune?
      return if limited?

      ENV.update(GC_ENV) { |_name, own, _zr| own }
      exec(env.merge(ADDED => "1"), RbConfig.ruby, script, *argv) if script
    end

    #: () -> void
    def yjit
      @pending = false
      RubyVM::YJIT.enable if Config.current.tune? && defined?(RubyVM::YJIT.enable)
    end

    private

    #: () -> bool
    def limited? = ENV.key?("RUBY_GC_MALLOC_LIMIT") || Binary.running?
  end
end
