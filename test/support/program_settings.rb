# frozen_string_literal: true

require "shellwords"

module Zr
  module Test
    # What a program test says about itself, in comments at the end of the
    # program (before its `__END__`), where they move no line number:
    #
    #   # zr-test: exit 1            its status, when it is not `exit 0`
    #   # zr-test: signal 15         or the signal that stops it
    #   # zr-test: env A=1 'B=x y'   added to its environment
    #   # zr-test: needs fibers      what the machine must have, all of it
    #                                (Harness::Requirements), and the
    #                                platforms, one of them (`macos`,
    #                                `linux`, `linux-gnu`, `linux-musl`,
    #                                `wasi`)
    #   # zr-test: ruby -w           options for ruby only
    #   # zr-test: limits run_mb=N   memory limits, or `build_mb=N`
    #
    # The words are split as a shell splits them. A setting that has more
    # than one comment has the words of each.
    module ProgramSettings
      NAMES = %w[exit signal env needs ruby limits].freeze
      COMMENT = /^# zr-test: *(\S*) *(.*)$/
      STATUS = /^# zr-test: *(?:exit|signal)\b.*\n?/
      # The settings of each program that a run has read, by its path.
      READ = {}

      module_function

      # The settings of the program at `path`, as `{ name => words }`, read
      # one time.
      def of(path) = READ[path] ||= parse(File.binread(path), path).freeze

      def parse(source, path)
        source.scan(COMMENT).each_with_object({}) do |(name, words), settings|
          NAMES.include?(name) or raise ArgumentError, "#{path}: no setting `# zr-test: #{name}`; give one of #{NAMES.join(", ")}"
          (settings[name] ||= []).concat(words.shellsplit)
        end
      end

      # Writes `status` (`exit 1`, or nil for `exit 0`) in the program at
      # `path`, in place of the one that it has.
      def write_status(path, status)
        source = File.binread(path).gsub(STATUS, "")
        source << "\n" unless source.empty? || source.end_with?("\n")
        source.insert(source.index(/^__END__$/) || source.size, "# zr-test: #{status}\n") if status
        File.binwrite(path, source)
        READ.delete(path)
      end
    end
  end
end
