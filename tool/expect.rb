# frozen_string_literal: true

require "etc"
require_relative "lib/zr/dev"
require_relative "../lib/zr/target"

module Zr
  module Dev
    module Commands
      # Writes the expected output of program tests and benchmarks from the
      # pinned ruby, the only reference for correct output
      # (test/support/program_case.rb).
      #
      #   zr-dev expect                               every test whose program is newer
      #   zr-dev expect test/programs/core/string     an area
      #   zr-dev expect --all test/programs/lang      write again, also if not newer
      #   zr-dev expect benchmark/bm_so_lists.rb      a benchmark, which runs from the root
      #   zr-dev expect --check                       write nothing; list what differs
      #
      # A test gets `foo.rb.expected` (stdout), `foo.rb.err.expected` when
      # stderr is not empty, and a `# zr-test: exit N` comment at the end of
      # the program when the status is not `exit 0`. Those come from macOS.
      # On Linux, the stdout and the stderr go to
      # `foo.rb.linux-gnu.expected` and `foo.rb.linux-gnu.err.expected`
      # (`linux-musl` under musl) when they are not macOS's, and the status
      # stays. When ruby does not finish, the old files stay.
      class Expect < Command
        summary "Write the expected output of program tests and benchmarks from the pinned ruby"
        usage "[--all] [--check] [path...]"
        host_ruby!

        PROGRAMS = Dev.path("test/programs")

        def defaults
          @all = false
          @check = false
        end

        def options(o)
          o.on("--all", "write every test, also one whose files are newer than its program") { @all = true }
          o.on("--check", "write nothing; list each test whose files differ from ruby") { @check = true }
        end

        def run(argv)
          Dev.pinned!(name)
          require_relative "../test/support/program_run"
          require_relative "../test/support/harness/reference"
          require_relative "../lib/zr/native/parallel"
          argv = [PROGRAMS] if argv.empty?
          tests = argv.flat_map { |path| candidates(File.expand_path(path)) }.uniq
          tests.select! { |test| stale?(test) } unless @all || @check
          results = Native::Parallel.map(tests, jobs: [Etc.nprocessors, 12].min, weight: ->(_) { 1 }) { |test| expect(test) }
          changed = tests.zip(results).filter_map { |test, result| "#{test.rel}: #{result}" if result }
          changed.each { |line| puts line }
          puts format("%d test(s) asked, %d %s", tests.size, changed.size, @check ? "differ from ruby" : "written")
          !@check || changed.empty?
        end

        # The programs below `path`, with or without expected output yet. A
        # program test runs in test/programs, and any other program (a
        # benchmark) in the root.
        def candidates(path)
          root = path == PROGRAMS || path.start_with?("#{PROGRAMS}/") ? PROGRAMS : ROOT
          paths = File.file?(path) ? [path] : Dir[File.join(path, "**/*.rb")].sort
          paths.reject { |file| file.include?(".rb.files/") }.map { |file| Test::Case.new(root, file.delete_prefix(File.join(root, ""))) }
        end

        # A test whose expected output is missing or older than its program.
        def stale?(test)
          expected = test.beside("expected")
          !File.file?(expected) || File.mtime(expected) < File.mtime(test.path)
        end

        # Runs ruby on `test` and writes its files. Returns nil when nothing
        # changed, else what did.
        def expect(test)
          answer = Test::ProgramRun.ruby(test, ruby: [Dev.ruby], env: Harness::Reference.env)
          return "ruby did not finish; the old files stay" unless answer

          want = files_for(test, answer)
          changed = want.reject { |suffix, bytes| test.read(suffix) == bytes }
          status = [answer.code, answer.signal] unless linux? || test.status == [answer.code, answer.signal]
          return nil if changed.empty? && !status

          what = [*changed.keys, *("status" if status)].join(", ")
          return "differs: #{what}" if @check

          write_status(test, answer) if status
          changed.each do |suffix, bytes|
            bytes ? File.binwrite(test.beside(suffix), bytes) : File.delete(test.beside(suffix))
          end
          "wrote #{what}"
        end

        # Writes the status into the program. The program is then newer than
        # its output, which is still its output (`stale?`).
        def write_status(test, answer)
          status = answer.signal ? "signal #{answer.signal}" : "exit #{answer.code}"
          Test::ProgramSettings.write_status(test.path, (status unless status == "exit 0"))
          FileUtils.touch(test.beside("expected")) if test.read("expected")
        end

        def linux? = RUBY_PLATFORM.include?("linux")

        # `{ suffix => bytes }` for each file of `answer`; nil removes one.
        def files_for(test, answer)
          return { "expected" => answer.stdout, "err.expected" => (answer.stderr unless answer.stderr.empty?) } unless linux?

          name = Zr::Target.host_triple.end_with?("-musl") ? "linux-musl" : "linux-gnu"
          { "#{name}.expected" => (answer.stdout unless answer.stdout == test.read("expected")),
            "#{name}.err.expected" => (answer.stderr unless answer.stderr == (test.read("err.expected") || "".b)) }
        end
      end
    end
  end
end
