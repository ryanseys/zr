# frozen_string_literal: true

# `<<` joins what ruby knows of the bytes of the two Strings, which
# ObjectSpace.dump shows as the coderange.

require "objspace"

def known(string) = ObjectSpace.dump(string)[/"coderange":"(\w+)"/, 1] || "unknown"
def encoding(string) = string.encoding.to_s

# A new String of these bytes, scanned or not.
def text(bytes, name, scanned: true)
  string = String.new(bytes, encoding: name)
  string.valid_encoding? if scanned
  string
end

pieces = [
  ["", "UTF-8"], ["abc", "UTF-8"], ["\u00e9t\u00e9", "UTF-8"], ["\xE3\x81", "UTF-8"], ["", "US-ASCII"], ["abc", "US-ASCII"],
  ["\xFF", "US-ASCII"], ["", "BINARY"], ["abc", "BINARY"], ["\xFF\xFE", "BINARY"], ["", "Shift_JIS"], ["abc", "Shift_JIS"], ["\x82\xA0", "Shift_JIS"],
  ["\x82", "Shift_JIS"], ["a\0b\0", "UTF-16LE"], ["", "UTF-16LE"], ["\0\xD8", "UTF-16LE"], ["\xE9", "ISO-8859-1"], ["abc", "UTF-7"]
]

pieces.each do |bytes, name|
  puts "#{bytes.b.inspect} in #{name}"
  pieces.each do |other_bytes, other_name|
    results = [true, false].product([true, false]).map do |first, second|
      string = text(bytes, name, scanned: first)
      other = text(other_bytes, other_name, scanned: second)
      begin
        same = string << other
        raise "another String" unless same.equal?(string)

        "#{string.b.inspect} #{encoding(string)} #{known(string)} #{known(other)}"
      rescue Encoding::CompatibilityError => e
        "#{e.message} #{known(string)} #{known(other)}"
      end
    end
    puts "  #{other_bytes.b.inspect} in #{other_name}: #{results.uniq.join(' | ')}"
  end
end

# A code point.
pieces.each do |bytes, name|
  [97, 233, 0x3042].each do |point|
    results = [true, false].map do |scanned|
      string = text(bytes, name, scanned: scanned)
      string << point
      "#{string.b.inspect} #{encoding(string)} #{known(string)}"
    rescue RangeError => e
      e.message
    end
    puts "#{bytes.b.inspect} in #{name} << #{point}: #{results.uniq.join(' | ')}"
  end
end

# A String onto itself, through each growth.
string = +"ab\u00e9"
8.times { string << string }
p string.size, string == "ab\u00e9" * 256, known(string)

# The receiver can freeze while its argument converts.
class Freezer
  def initialize(string) = @string = string

  def to_str
    @string.freeze
    "late"
  end
end

target = +"early"
begin
  target << Freezer.new(target)
rescue FrozenError => e
  puts e.message
end
p target
