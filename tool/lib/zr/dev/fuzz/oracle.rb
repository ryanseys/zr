# frozen_string_literal: true

require "fileutils"
require_relative "../../../../../lib/zr/machine/host/launch"
require_relative "../../../../../test/support/harness/child"
require_relative "../../../../../test/support/harness/normalize"
require_relative "../../../../../test/support/harness/reference"

module Zr
  module Dev
    module Fuzz
      # Runs one program under ruby and as a zr binary, and gives the
      # verdict. Each program runs in a new directory of its own, as
      # `prog.rb`, so the two backtraces name the same file.
      #
      # A program that ruby cannot run within its limits, or that gives
      # ruby two answers, is no test of zr: its verdict is `invalid`. When
      # zr differs, the oracle runs both again: zr that gives two answers
      # is `flaky` (often a fault of the collector).
      class Oracle
        # The verdict, the answers (ruby's and zr's, Harness::Answer), the
        # build, and the seconds that the check took.
        Result = Struct.new(:verdict, :ruby, :zr, :build, :seconds, keyword_init: true) do
          def same? = verdict.same?
          def invalid? = verdict.kind == "invalid"
          def failure? = !same? && !invalid?
        end

        NAME = "prog.rb"

        # Seconds that ruby can take, and megabytes that a run can use.
        RUBY_SECONDS = 10
        MEGABYTES = 1024

        attr_reader :builder

        def initialize(builder:, work:, ruby_seconds: RUBY_SECONDS, keep: false)
          @builder = builder
          @work = work
          @ruby_seconds = ruby_seconds
          @keep = keep
          @count = 0
          @lock = Mutex.new
          FileUtils.mkdir_p(@work)
        end

        # The verdict of `source`. With `confirm`, a difference is checked
        # by a second run of each side.
        def check(source, confirm: true)
          (result, seconds) = Dev.timed { check_in(fresh_dir, source, confirm) }
          result.seconds = seconds
          result
        end

        # What ruby alone answers for `source` (the generator's own check).
        def ruby_only(source)
          dir = fresh_dir
          run = File.join(dir, "run")
          FileUtils.mkdir_p(run)
          File.binwrite(File.join(run, NAME), source)
          ruby(run)
        ensure
          FileUtils.rm_rf(dir) if dir && !@keep
        end

        HOST = File.expand_path("host.rb", __dir__)

        # What `source` gives when it runs hosted on the zr at `pin`: CRuby
        # over zr's kernel, with no build. Slower than a binary, so it gets
        # a minute.
        def hosted(source, pin)
          dir = fresh_dir
          run = File.join(dir, "run")
          FileUtils.mkdir_p(run)
          File.binwrite(File.join(run, NAME), source)
          answer, = Harness::Child.run([Dev.ruby, "--yjit", HOST, pin, NAME], cwd: run, seconds: 60, megabytes: 4096,
                                                                              env: Machine::Host::STACK.merge(@builder&.env || {}))
          normalize(answer, run)
        ensure
          FileUtils.rm_rf(dir) if dir && !@keep
        end

        # Where the fault of a failure is: "compiler" when zr refused or
        # failed to build it, or when the hosted run gives ruby's answer;
        # "kernel" when the hosted run gives the binary's answer (the core
        # library or the kernel, which both share); "mixed" when all three
        # differ; "host-error" when the hosted run itself fails.
        def layer(source, result, pin)
          return "compiler" if result.build && !result.build.ok?
          return nil unless result.zr

          host = hosted(source, pin)
          return "host-error" unless host.code.is_a?(Integer) || host.signal
          return "kernel" if Classify.parts(host) == Classify.parts(result.zr)
          return "compiler" if Classify.parts(host) == Classify.parts(result.ruby)
          return "host-error" if Classify.text(host.stderr).match?(/zr: internal error|\(Zr::/)

          "mixed"
        end

        private

        def check_in(dir, source, confirm)
          run = File.join(dir, "run")
          FileUtils.mkdir_p(run)
          File.binwrite(File.join(run, NAME), source)
          want, ruby_seconds = timed_ruby(run)
          return invalid("ruby #{want.code}", want) unless want.code.is_a?(Integer)

          bin = File.join(dir, "program")
          build = @builder.build(dir: run, file: NAME, out: bin)
          got = build.ok? ? binary(bin, run, ruby_seconds) : nil
          verdict = Classify.verdict(want, build, got)
          if confirm && !verdict.same? && build.ok?
            return invalid("ruby gives two answers", want) unless Classify.parts(ruby(run)) == Classify.parts(want)

            again = binary(bin, run, ruby_seconds)
            unless Classify.parts(again) == Classify.parts(got) || same_fault?(verdict, Classify.run_verdict(want, again))
              verdict = Verdict.new(kind: "flaky", key: verdict.kind, detail: "zr gives two answers: #{verdict.detail}")
            end
          end
          Result.new(verdict: verdict, ruby: want, zr: got, build: build)
        ensure
          FileUtils.rm_rf(dir) unless @keep
        end

        # Whether two runs crashed in the same way. The report of a crash has
        # the addresses and the process map of its own run, so two reports
        # are never equal.
        def same_fault?(first, second) = %w[bug crash].include?(first.kind) && [first.kind, first.key] == [second.kind, second.key]

        def invalid(why, ruby) = Result.new(verdict: Verdict.new(kind: "invalid", key: why, detail: why), ruby: ruby)

        def fresh_dir
          n = @lock.synchronize { @count += 1 }
          dir = File.join(@work, n.to_s)
          FileUtils.mkdir_p(dir)
          File.realpath(dir)
        end

        def timed_ruby(run)
          Dev.timed { ruby(run) }
        end

        def ruby(run)
          answer, = Harness::Child.run([Dev.ruby, NAME], cwd: run, seconds: @ruby_seconds, megabytes: MEGABYTES,
                                                         env: Harness::Reference.env)
          normalize(answer, run)
        end

        # The binary gets twice ruby's time, and 5 seconds more for its
        # start.
        def binary(bin, run, ruby_seconds)
          answer, = Harness::Child.run([bin], cwd: run, seconds: [ruby_seconds * 2 + 5, 10].max, megabytes: MEGABYTES,
                                              env: @builder.env)
          normalize(answer, run)
        end

        # The directories that hold the default gems and the bundled gems
        # of ruby and of zr's vendored copy: a library's frames name the
        # same file under either, so only the part after them counts.
        LIBRARY = %r{\S*/lib/ruby/(?:gems/)?\d[\w.+-]*/(?=\S)}

        def normalize(answer, run)
          return answer unless answer.code.is_a?(Integer) || answer.signal

          answer = Harness::Normalize.answer(answer, File.join(run, NAME), run)
          answer.stdout = answer.stdout.gsub(LIBRARY, "<lib>/")
          answer.stderr = answer.stderr.gsub(LIBRARY, "<lib>/")
          answer
        end
      end
    end
  end
end
