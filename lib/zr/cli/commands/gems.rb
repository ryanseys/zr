# frozen_string_literal: true

require_relative "../command"
require_relative "../options"
require_relative "../refusals"

module Zr
  module CLI
    module Commands
      # `zr gems [--gem ...] [--gemfile PATH] [--target TRIPLE] [--json] [FILE]`:
      # every gem that a build can read, or with FILE, the gems that FILE's
      # build reads.
      class Gems < Command
        # A table: one row for each gem, and the version range of a port's C.
        #: (Array[Manifest::Row] rows) -> String
        def self.table(rows)
          return "no gems\n" if rows.empty?

          width = [rows.map { |row| row.name.size }.max, 4].max
          lines = rows.map do |row|
            port = Library::Ports::ALL[row.name]
            note = port && row.source != "stdlib" ? "  C: zr's port, #{port.compat}" : ""
            format("%-#{width}s  %-10s %s%s", row.name, row.version, row.source, note).rstrip
          end
          "#{format("%-#{width}s  %-10s %s", "NAME", "VERSION", "SOURCE")}\n#{lines.join("\n")}\n"
        end

        #: () -> bool
        def reads_help? = true

        #: (Array[String] argv) -> void
        def run(argv)
          require "json"
          require_relative "../../manifest"
          json = !argv.delete("--json").nil?
          opts = Options.parse(name, argv)
          input = opts[:input]
          Errors.file!(input) if input
          source = input ? File.read(input) : ""
          gem_set = Options.gem_set(source)
          rows = if input
                   of_file(input, source, gem_set, Options.target_for(opts[:triple], opts[:emit], name))
                 else
                   Manifest.all(gem_set)
                 end
          json ? puts(JSON.generate(rows.map(&:to_h))) : print(Gems.table(rows))
        end

        private

        # The gems that the build of `input`, whose text is `source`, reads.
        # A refused form stops as a build does, and a file that does not
        # parse as `zr -c` does.
        #: (String input, String source, GemSet gem_set, Target target) -> Array[Manifest::Row]
        def of_file(input, source, gem_set, target)
          require_relative "../../runtime"
          support = EvalSupport.for(target)
          hir = Hir.build(source, input, BuildOptions.new(target: target, gem_set: gem_set), prebuilt: support, extensions: Ext)
          Manifest.of_program(hir, support, gem_set)
        rescue Refused => e
          warn Refusals.refusal_report(e)
          exit REFUSED
        rescue SyntaxError, ArgumentError => e
          # An ArgumentError is the parse's when ruby does not know the file's encoding.
          raise unless e.is_a?(SyntaxError) || Refusals.syntax_warnings(input, source, Hir::Switches::NONE)

          abort Refusals.syntax_text("zr", e).chomp
        end
      end
    end
  end
end
