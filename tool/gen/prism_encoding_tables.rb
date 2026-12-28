# frozen_string_literal: true

require_relative "../gen"

module Zr
  module Dev
    module Commands
      class Gen
        # Writes lib/zr/runtime/ext/prism/ruby/encoding_tables.rb from the bundled
        # prism's src/encoding.c and include/prism/internal/encoding.h
        # (`Dev.prism`). The file
        # contains the Unicode code point ranges, the byte tables, the UTF-8
        # decoder's state table, each encoding's name and kind in
        # pm_encoding_t order, the forms of each kind's characters, and the names that pm_encoding_find accepts.
        class PrismEncodingTables < Generator
          writes "lib/zr/runtime/ext/prism/ruby/encoding_tables.rb"

          def c_source(path) = Dev.prism(path)

          def numbers(text) = text.scan(/0x\h+|\d+/).map { |n| Integer(n) }

          # The numbers of `static const T name[...] = { ... };`.
          def array(source, name)
            body = source[/\b#{name}\[[^\]]*\]\s*=\s*\{(.*?)\};/m, 1] or raise "no #{name}"
            numbers(body.gsub(%r{//[^\n]*|/\*.*?\*/}m, ""))
          end

          def table_literal(values)
            raise "a byte table has #{values.size} entries" unless values.size == 256

            values.pack("C*").unpack1("H*").scan(/../).each_slice(16).map { |row| "      \"#{row.map { |h| "\\x#{h}" }.join}\"" }.join(" \\\n")
          end

          # A code point's properties from C's three-stage table: a hash from
          # each property (:uppercase or :digit) to inclusive ranges with
          # the prism version number that first has them.
          def unicode_ranges(source, options)
            versions = options.scan(/PM_OPTIONS_VERSION_(CRUBY_\w+)\s*=\s*(\d+)/).to_h { |name, value| [name, Integer(value)] }
            properties = source.scan(/^#define ([UD]\d+) \(\w+ \| \(PM_OPTIONS_VERSION_(CRUBY_\w+) <</).to_h do |name, version|
              [name, [name.start_with?("U") ? :uppercase : :digit, versions.fetch(version)]]
            end

            blocks = ->(name) { source[/\b#{name}\[\d+\]\[\d+\] = \{(.*?)^\};/m, 1].scan(/\] = \{(.*?)\}/m).flatten }
            root = array(source, "pm_unicode_root")
            middle = blocks.call("pm_unicode_middle").map { |row| numbers(row) }
            leaf = blocks.call("pm_unicode_leaf").map { |row| row.scan(/\w+/).map { |name| properties[name] } }

            ranges = { uppercase: [], digit: [] }
            root.flat_map { |m| middle.fetch(m).flat_map { |l| leaf.fetch(l) } }.each_with_index do |property, codepoint|
              next if property.nil?

              name, version = property
              last = ranges.fetch(name).last
              if last && last[1] == codepoint - 1 && last[2] == version
                last[1] = codepoint
              else
                ranges.fetch(name) << [codepoint, codepoint, version]
              end
            end
            ranges
          end

          def ranges_literal(ranges)
            ranges.map { |low, high, version| format("0x%X, 0x%X, %d", low, high, version) }
                  .each_slice(5).map { |row| "        #{row.join(", ")}," }.join("\n")
          end

          # The forms of a multibyte encoding's characters above ASCII
          # (PM_ENCODING_<kind>_FORMS): whether they are uppercase, then the
          # inclusive range of each byte.
          def forms(source, kind)
            body = source[/^#define PM_ENCODING_#{kind}_FORMS\(X\) \\\n((?:.*\\\n)*.*\n)/, 1] or raise "no forms of #{kind}"
            body.scan(/X##_\d\((\w+), ([^)]*)\)/).map { |properties, bytes| [properties != "0", *numbers(bytes)] }
          end

          def write(io)
            source = c_source("src/encoding.c")
            header = c_source("include/prism/internal/encoding.h")
            unicode = unicode_ranges(source, c_source("include/prism/internal/options.h"))

            order = header[/typedef enum \{((?:(?!typedef).)*?)\} pm_encoding_type_t;/m, 1].scan(/^\s*PM_ENCODING_(\w+)/).flatten - %w[MAXIMUM]
            rows = source[/^const pm_encoding_t pm_encodings\[\] = \{(.*?)^\};/m, 1]
              .scan(/\[PM_ENCODING_(\w+)\]\s*=\s*\{(.*?)\}/m).to_h do |id, body|
                uppercase = body[/\.uppercase = pm_encoding_(\w+)_uppercase/, 1]
                [id, [body[/PM_ENCODING_NAME\("([^"]*)"\)/, 1], body[/\.kind = PM_ENCODING_KIND_(\w+)/, 1].to_sym, uppercase&.to_sym]]
              end
            raise "pm_encodings and pm_encoding_type_t disagree" unless rows.keys == order

            uppercase = source.scan(/^static const uint8_t pm_encoding_(\w+)_uppercase\[16\]/).flatten
            kinds = rows.values.map { |row| row[1] }.uniq - %i[SINGLE_BYTE ASCII UTF_8]
            names = []
            source[/^pm_encoding_find\(.*?^\}/m].scan(/ENCODING([12])\(((?:"[^"]*",\s*)+)PM_ENCODING_(\w+)\)/) do |_, list, id|
              list.scan(/"([^"]*)"/).flatten.each { |name| names << [name, id] }
            end

            io.print <<~RUBY
              # frozen_string_literal: true
              # shareable_constant_value: literal

              # Generated by `zr-dev gen prism_encoding_tables` from the bundled prism's
              # src/encoding.c. Do not edit. Derived from prism's C (MIT); see
              # THIRD_PARTY_NOTICES.md.

              module Prism
                module Ruby
                  module Encodings
                    # The code points that begin a constant name
                    # (uppercase and titlecase) and the decimal digits, as
                    # inclusive ranges with the Ruby version, as prism numbers
                    # it, that first has them.
                    UNICODE_UPPERCASE = [
              #{ranges_literal(unicode.fetch(:uppercase))}
                    ].freeze

                    UNICODE_DIGIT = [
              #{ranges_literal(unicode.fetch(:digit))}
                    ].freeze

                    # pm_utf_8_dfa: 256 byte types, then 16 transitions per state.
                    UTF_8_DFA = #{array(source, "pm_utf_8_dfa").inspect}.freeze

                    # pm_encoding_ascii_table.
                    ASCII_TABLE = (
              #{table_literal(array(source, "pm_encoding_ascii_table"))}
                    ).b.freeze

                    # pm_encoding_<name>_uppercase: a bit for each byte from 0x80
                    # that is an uppercase letter.
                    UPPERCASE_BITS = {
              #{uppercase.map { |name| "        #{name}: \"#{array(source, "pm_encoding_#{name}_uppercase").map { |byte| format("\\x%02x", byte) }.join}\".b.freeze," }.join("\n")}
                    }.freeze

                    # PM_ENCODING_<kind>_FORMS: for each form of a character above
                    # ASCII, whether it is uppercase and the range of each byte.
                    FORMS = {
              #{kinds.map { |kind| "        #{kind}: [\n#{forms(source, kind).map { |form| "          #{form.inspect}," }.join("\n")}\n        ]," }.join("\n")}
                    }

                    # pm_encodings, in pm_encoding_type_t order: the name, the
                    # kind, and the uppercase table.
                    ENCODINGS = {
              #{order.map { |id| "        #{id.to_sym.inspect} => #{rows.fetch(id).inspect}," }.join("\n")}
                    }

                    # pm_encoding_find's names, compared without case, in its order.
                    NAMES = [
              #{names.map { |name, id| "        [#{name.inspect}, #{id.to_sym.inspect}]," }.join("\n")}
                    ]
                  end
                end
              end
            RUBY
          end
        end
      end
    end
  end
end
