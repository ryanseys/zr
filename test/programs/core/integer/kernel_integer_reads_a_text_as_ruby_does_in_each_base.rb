# Integer() of texts at the edge of what a number is, in each kind of base:
# where a NUL ends a number, where an underscore can be, and which of the
# errors comes first.
TEXTS = ["1", "", " ", "-", "+ 1", "0x", "0x ", "0", "00", "0_", "0_5", "0__5", "09", "0b2", "0o8", "1_0\0zz", "10\0zz", "1_0 \0zz", "0_5\0x",
         "99999999999999999999\0zz", "99999999999999999999 \0zz", "99999999999999999999_\0zz", "99999999999999999999 z",
         "18446744073709551615\0", "18446744073709551616\0", "0_18446744073709551616", "1 2", " 12 ", "\0", "1__2", "_1", "1_", "0x_1",
         "0_x1", "-0x1f", "- 1", "+0b11", "0b", "0o", "0d", "0d9", "z", "\v12\f\r\n", "0 ", "0\0", "0 1", "0_0_0", "0_0__0", "0_0_", "00x1"].freeze
BASES = [0, -1, 1, 2, 8, 10, 16, 36, 37, 99, -2, -8, -10, -16, -36, -37].freeze

def result
  yield
rescue StandardError => e
  e.message.delete_prefix("invalid ")[0, 9]
end

TEXTS.each { |text| puts "#{text.inspect}: #{BASES.map { |base| result { Integer(text, base) } }.join(", ")}" }

def full
  p yield
rescue StandardError => e
  puts "#{e.class}: #{e.message}"
end

full { Integer("1", 2**40) }
full { Integer("1", 2**70) }
full { Integer("1", -2**40) }
full { Integer("10", 8.7) }
full { Integer("1", nil) }
full { Integer("1", "2") }
full { Integer("12".encode("UTF-16LE"), 10, exception: false) }
full { Integer("1", 99, exception: false) }
full { Integer(" ", 99, exception: false) }
full { Integer("", 99) }
full { Integer("\xFF1") }
