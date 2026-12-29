# frozen_string_literal: true

module Zr
  module Harness
    # The host requirement for each `needs:` name. A program gives a
    # name in a program test's `# zr-test: needs`
    # (test/support/program_settings.rb).
    module Requirements
      # True when libssl 3 is where `require "openssl"` looks for it
      # (lib/zr/runtime/ext/openssl/ossl/library.rb). On macOS that is only
      # OPENSSL_DIR's lib when OPENSSL_DIR is set, else the Homebrew and
      # MacPorts prefixes. A glibc binary opens it on the host that runs
      # it, so the check runs there. A static musl binary and a wasm
      # module cannot open a library.
      def self.libssl?(runner)
        return glibc_libssl?(runner) if runner.target.libc == :glibc

        runner.platform == "macos" && macos_libssl?
      end

      # Whether this Mac has libssl 3 where a macOS binary looks for it.
      def self.macos_libssl?
        prefix = ENV.fetch("OPENSSL_DIR", "")
        dirs = prefix.empty? ? %w[/opt/homebrew/opt/openssl@3/lib /usr/local/opt/openssl@3/lib /opt/local/lib] : [File.join(prefix, "lib")]
        dirs.any? { |dir| File.exist?(File.join(dir, "libssl.3.dylib")) }
      end

      # Whether the host that runs the glibc target's binaries (through
      # `ZR_TEST_EXEC`, or this one) has libssl.so.3 in a directory that
      # the dynamic loader searches. One check for each target, which the
      # test threads share.
      GLIBC_LIBSSL = Hash.new
      GLIBC_LOCK = Mutex.new

      def self.glibc_libssl?(runner)
        GLIBC_LOCK.synchronize do
          GLIBC_LIBSSL.fetch(runner.target.triple) do |triple|
            dirs = ["/usr/lib/#{runner.target.arch}-linux-gnu", "/usr/lib64", "/usr/lib", "/usr/local/lib"]
            check = "for d in #{dirs.join(" ")}; do test -e $d/libssl.so.3 && exit 0; done; exit 1"
            GLIBC_LIBSSL[triple] = system(*runner.exec, "/bin/sh", "-c", check, out: File::NULL, err: File::NULL) == true
          end
        end
      end

      # True when the tests do not run as root, as on a developer machine:
      # root may change any id and chroot, so a test of what a user is
      # refused gives other answers (a container that runs as root).
      def self.nonroot?(_runner) = !Process.euid.zero?

      # True when the shell runs under any argv0, as the commands that
      # the tests start do on macOS and glibc systems. A busybox
      # multi-call binary (Alpine's sh and its other commands) picks what
      # it runs by argv0, so `["sh", "my-shell"]` finds nothing to run.
      def self.argv0?(_runner)
        sh = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { |dir| File.join(dir, "sh") }.find { |path| File.executable?(path) }
        !sh.nil? && File.basename(File.realpath(sh)) != "busybox"
      end

      # True when the target's binary can open a library as it runs: a
      # binary that ld.so or dyld loads. A static musl binary has no
      # dynamic loader, and a wasm module none at all, so FFI and fiddle
      # (and libffi, which FFI opens for its calls and callbacks) cannot
      # load there.
      def self.dlopen?(runner) = %i[dynamic darwin].include?(runner.target.link)

      # True when the target can start a Fiber, and so a Thread, which runs
      # on one: a wasm module cannot switch stacks, as WASI has no stack
      # to allocate (no Asyncify yet, docs/explanation/roadmap.md).
      def self.fibers?(runner) = !runner.wasm?

      # The parts of POSIX that WASI preview 1 has no call for, so a wasm
      # module cannot have them (wasi/missing.rb fails each with ENOTSUP or
      # ENOSYS). Each is true on every native target.
      #
      # pipes: pipe(2), and so IO.pipe, a FIFO's other end and dup.
      def self.pipes?(runner) = !runner.wasm?

      # processes: a child process or a signal to one: fork, spawn,
      # system, exec, IO.popen, backticks and Process.kill.
      def self.processes?(runner) = !runner.wasm?

      # sockets: socket(2) and getaddrinfo, and so every socket class.
      def self.sockets?(runner) = !runner.wasm?

      # pty: a pseudo-terminal (PTY.open, PTY.spawn).
      def self.pty?(runner) = !runner.wasm?

      # ffi: a call into C through libffi. Not `dlopen`: a static musl
      # binary has no dynamic loader, but calls into its own libc.
      def self.ffi?(runner) = !runner.wasm?

      # users: a passwd and group database (getpwuid, getgrgid, Etc::Group,
      # Dir.home of a user). A WASI guest has none: every lookup fails.
      def self.users?(runner) = !runner.wasm?

      # rlimits: resource limits and priorities (getrlimit, setpriority,
      # RLIMIT_*, PRIO_*, sysconf's OPEN_MAX), which sys/resource.h gives.
      def self.rlimits?(runner) = !runner.wasm?

      # modes: permission bits and owners. WASI has neither, so chmod and
      # umask change nothing, a file's mode is not the one it was made
      # with, and chown fails.
      def self.modes?(runner) = !runner.wasm?

      # byte_paths: a path name that is not UTF-8 (EUC-JP, Windows-31J,
      # binary). WASI's path calls take UTF-8 alone and fail with EILSEQ.
      def self.byte_paths?(runner) = !runner.wasm?

      CHECKS = { "libssl" => method(:libssl?), "nonroot" => method(:nonroot?), "argv0" => method(:argv0?),
                 "dlopen" => method(:dlopen?), "fibers" => method(:fibers?), "pipes" => method(:pipes?),
                 "processes" => method(:processes?), "sockets" => method(:sockets?), "pty" => method(:pty?),
                 "ffi" => method(:ffi?), "users" => method(:users?), "rlimits" => method(:rlimits?),
                 "modes" => method(:modes?), "byte_paths" => method(:byte_paths?) }.freeze

      def self.met?(name, runner) = CHECKS.fetch(name).call(runner)
    end
  end
end
