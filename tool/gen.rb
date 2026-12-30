# frozen_string_literal: true

require_relative "lib/zr/dev"

module Zr
  module Dev
    module Commands
      # `zr-dev gen <name>` writes one generated file again, and
      # `zr-dev gen all` writes every one. `--check` writes nothing and
      # fails when a file is out of date. Each generated file has a header
      # that names its generator; do not edit such a file by hand.
      #
      # A generator reads a reference: the running ruby, a CRuby source file
      # at RUBY_REVISION (`Dev.cruby`), prism's C (`Dev.prism`), or zr's own
      # runtime. A generator that reads the running ruby is `host_ruby!`: it
      # runs only under the ruby that `.ruby-version` pins. `ruby_version`
      # comes first: the others read the record that it writes.
      class Gen < Group
        summary "Write a generated file again, or check it (--check)"

        commands({
          "all" => ["Every generator below, in order", -> { All }],
          "ruby_version" => ["lib/zr/ruby_version.rb and its runtime twin: the ruby that .ruby-version pins",
                             -> { require_relative "gen/ruby_version"; RubyVersion }],
          "features" => ["lib/zr/hir/features.rb: the names require accepts", -> { require_relative "gen/features"; Features }],
          "libsystem" => ["lib/zr/obj/macho/libsystem.rb: the names libSystem defines", -> { require_relative "gen/libsystem"; Libsystem }],
          "encodings" => ["lib/zr/runtime/core/encodings.rb: the encodings ruby knows", -> { require_relative "gen/encodings"; Encodings }],
          "transcode" => ["lib/zr/runtime/core/transcode.rb: the single-byte tables", -> { require_relative "gen/transcode"; Transcode }],
          "emoji" => ["lib/zr/runtime/core/emoji.rb: the carriers' emoji", -> { require_relative "gen/emoji"; Emoji }],
          "builtin_lines" => ["lib/zr/runtime/core/builtin_lines.rb: CRuby's own Ruby methods",
                              -> { require_relative "gen/builtin_lines"; BuiltinLines }],
          "yarv_insns" => ["lib/zr/runtime/core/yarv_insns.rb: the names of ruby's YARV instructions",
                           -> { require_relative "gen/yarv_insns"; YarvInsns }],
          "redefinitions" => ["lib/zr/runtime/core/redefinitions.rb: the core methods whose redefinition warns",
                              -> { require_relative "gen/redefinitions"; Redefinitions }],
          "unicode" => ["lib/zr/runtime/core/unicode.rb: the case mappings", -> { require_relative "gen/unicode"; Unicode }],
          "cjk" => ["lib/zr/runtime/core/cjk.rb: the multibyte code points", -> { require_relative "gen/cjk"; Cjk }],
          "enc_mb" => ["lib/zr/runtime/kernel/enc_mb.rb: the multibyte walkers", -> { require_relative "gen/enc_mb"; EncMb }],
          "onig_unicode" => ["lib/zr/runtime/core/regexp/unicode_tables.rb and lib/zr/runtime/kernel/onig_tables.rb: Onigmo's Unicode tables",
                            -> { require_relative "gen/onig_unicode"; OnigUnicode }],
          "onig_encodings" => ["lib/zr/runtime/core/regexp/onig/encoding_tables.rb: Onigmo's encodings past UTF-8",
                               -> { require_relative "gen/onig_encodings"; OnigEncodings }],
          "tables" => ["lib/zr/runtime/*/os/<os>/: this OS's errno, fcntl, etc and socket", -> { require_relative "gen/tables"; Tables }],
          "nkf" => ["lib/zr/runtime/ext/nkf/tables.rb: nkf's conversion tables", -> { require_relative "gen/nkf"; Nkf }],
          "openssl_constants" => ["lib/zr/runtime/ext/openssl/ossl/constants.rb: openssl's Integer constants",
                                  -> { require_relative "gen/openssl_constants"; OpensslConstants }],
          "date_zonetab" => ["lib/zr/runtime/ext/date/zonetab.rb: the zone names of Date's loose parse",
                             -> { require_relative "gen/date_zonetab"; DateZonetab }],
          "ryu_tables" => ["lib/zr/runtime/kernel/ryu_tables.rb: Ryu's powers of five, computed",
                           -> { require_relative "gen/ryu_tables"; RyuTables }],
          "zlib_tables" => ["lib/zr/runtime/kernel/zlib_tables.rb: zlib's tables, computed as zlib's C computes them",
                            -> { require_relative "gen/zlib_tables"; ZlibTables }],
          "prism" => ["lib/zr/runtime/ext/prism/ruby/*.rb: the pure-Ruby prism", -> { require_relative "gen/prism"; PrismRuby }],
          "prism_encoding_tables" => ["lib/zr/runtime/ext/prism/ruby/encoding_tables.rb: prism's encodings",
                                      -> { require_relative "gen/prism_encoding_tables"; PrismEncodingTables }],
          "capi" => ["docs/reference/c-api.md: the C API that zr gives C extensions", -> { require_relative "gen/capi"; CApi }],
          "gem-compat" => ["docs/reference/gem-compat.md: how far each gem gets, from log/gems/compat.tsv",
                           -> { require_relative "gen/gem_compat"; GemCompat }],
          "startup_order" => ["lib/zr/native/startup_order.rb: the runtime's functions that programs enter first",
                              -> { require_relative "gen/startup_order"; StartupOrder }],
          "perf" => ["docs/explanation/performance.md: the newest benchmark reports", -> { require_relative "gen/perf"; Perf }],
          "targets" => ["README.md and docs/reference/targets.md: the tables of targets", -> { require_relative "gen/targets"; Targets }]
        })

        # Runs every generator that this host can run, and warns for each
        # other one: libsystem reads macOS's libSystem (`host_os`). A
        # generator that needs a checkout (RUBY_SRC, PRISM_SRC) stops the
        # run when the checkout is missing. Three are never in the run (APART):
        # `openssl_constants`, whose order comes from the host's OpenSSL
        # build (tool/gen/openssl_constants.rb), so run it by name and read
        # the diff (test/unit/openssl_constants_test.rb compares the rows);
        # `gem-compat`, whose table (log/gems/compat.tsv) is not committed,
        # so only a machine that swept the gems writes the page; and
        # `startup_order`, whose list each change to the runtime changes
        # (tool/gen/startup_order.rb).
        class All < Command
          APART = %w[all openssl_constants gem-compat startup_order].freeze

          summary "Every generator, in order"
          usage "[--check] [--except NAME,...]"

          def defaults
            @check = false
            @except = [] #: Array[String]
          end

          def options(o)
            o.on("--check", "write nothing; fail when a file is out of date") { @check = true }
            o.on("--except NAME,...", Array, "run every generator but these") { |names| @except = names }
          end

          def run(_argv)
            unknown = @except - Gen.commands.keys
            fail!("no generator #{unknown.join(", ")}") unless unknown.empty?
            here, elsewhere = (Gen.commands.keys - APART - @except).partition { |word| generator(word).runs_here? }
            elsewhere.each { |word| warn "zr-dev gen all: #{word} runs only on #{generator(word).host_os}; skipped" }
            failed = @check ? stale(here) : here.reject { |word| generator(word).new("gen #{word}").start([]).zero? }
            failed.each { |word| warn "zr-dev gen all: #{word} failed" }
            failed.empty?
          end

          # The generators of `words` whose file is out of date. A check
          # writes nothing, so all of them run at once, each in its own
          # process; a generator that writes can feed the next one.
          def stale(words)
            answers = Dev.parallel_map(words, jobs: Etc.nprocessors) do |word|
              Open3.capture2e(RbConfig.ruby, File.join(ROOT, "tool/zr-dev.rb"), "gen", word, "--check")
            end
            answers.each { |out, _| $stdout.print(out) }
            words.zip(answers).reject { |_, (_, status)| status.success? }.map(&:first)
          end

          def generator(word) = Gen.commands.fetch(word).last.call
        end
      end

      # The byte tables that a generator writes into the kernel.
      module ByteTables
        # A binary String literal of `bytes` (Integers), as the kernel's
        # byte tables read: rows of 32 bytes joined by line continuations.
        # The later rows are inside the String, so they have no indent.
        def bytes_literal(bytes)
          rows = bytes.each_slice(32).map { |row| row.map { |byte| format("\\x%02X", byte) }.join }
          "\"#{rows.join("\\\n")}\""
        end

        # A def of `Zr::Kern` named `name` that gives `bytes`, under the
        # line `comment`.
        def emit_bytes(io, name, bytes, comment)
          io.print "  # #{comment}\n" if comment
          io.print "  #: () -> ptr\n  def #{name}\n    Machine.bytes(\n    #{bytes_literal(bytes)})\n  end\n"
        end
      end

      # One generated file. A subclass names the file with `writes`, and
      # prints it into `io` in `write(io)`.
      class Generator < Command
        include ByteTables

        class << self
          def writes(rel = nil)
            rel ? @writes = rel : @writes
          end
        end

        usage "[--check]"

        def defaults = @check = false

        def options(o) = o.on("--check", "write nothing; fail when the file is out of date") { @check = true }

        def check? = @check

        def run(_argv)
          Dev.pinned!(name) if self.class.host_ruby?
          Dev.write(self.class.writes, check: check?) { |io| write(io) }
        end

        def write(_io) = raise(NotImplementedError, "#{self.class} writes nothing")

        # The tables come from what ruby answers, also from the errors that
        # it raises for a conversion.

        # The block's value, or nil when ruby cannot convert.
        def converted
          yield
        rescue EncodingError
          nil
        end

        # The block's value, or the message of ruby's conversion error.
        def conversion_message
          yield
        rescue EncodingError => e
          e.message
        end
      end
    end
  end
end
