# frozen_string_literal: true
# shareable_constant_value: literal

# Derived from prism's C (MIT); see THIRD_PARTY_NOTICES.md.

module Prism
  module Ruby
    # pm_source_line_t: what one line of a source is, for the search for a
    # script's shebang and its end. `shebang` is :none, :ruby or :other,
    # `bom` is whether a byte order mark starts it, and `end_marker` whether
    # the line is __END__.
    SourceLine = Struct.new(:shebang, :bom, :end_marker) do
      # pm_source_line_scan, on a binary line with its newline.
      def self.scan(line, first_line)
        bom = first_line && line.start_with?("\xEF\xBB\xBF".b)
        line = line.byteslice(3..) if bom

        # A shebang needs a byte after `#!`, and must start the source.
        if !bom && line.bytesize > 2 && line.start_with?("#!")
          return new(line.include?("ruby") ? :ruby : :other, bom, false)
        end

        new(:none, bom, ["__END__", "__END__\n", "__END__\r\n"].include?(line))
      end
    end
  end
end
