# ruby's conversion errors have UTF-8 messages (rb_enc_raise), and most others
# are ASCII-8BIT (rb_raise). A message that shows a program's text can take the
# encoding of that text.
class Foo
  def inspect = "a Foo"
end

class Fé
  def inspect = "a Fé"
end

MATCH = /b/.match("abc")

# Sends `name` with each list of arguments to a fresh copy of `receiver`.
def refused(receiver, calls)
  calls.each do |name, *lists|
    lists.each do |args|
      result = receiver.dup.public_send(name, *args) {}
      puts "#{name} #{args.inspect}: #{result.class}"
    rescue StandardError => e
      puts "#{name} #{args.inspect}: #{e.class}: #{e.message.b.inspect} #{e.message.encoding}"
    end
  end
end

refused("a", [
          [:strip, [1], [nil], [Foo.new], [Fé.new]], [:lstrip, [1]], [:delete, [], [1], [Fé.new]], [:count, [], [1]], [:squeeze, [1]],
          [:+, [1], [nil]], [:*, ["b"], [-1]], [:tr, ["a"], [1, 2], ["a", 1]], [:center, [], ["x"], [3, 5], [2, ""]], [:chomp, [1]], [:delete_prefix, [1]],
          [:delete_suffix, [1]], [:start_with?, [1], [Fé.new]], [:end_with?, [1], [Foo.new]], [:sub, [], [1, 2], ["a", 2], ["a", "b", "c"]],
          [:gsub, [1, 2], ["a", 2], ["a", Fé.new]], [:gsub!, ["a", "b", "c"]], [:split, [1], ["a", "b"]], [:scan, [1], [Foo.new]], [:index, [1], ["a", "b"]],
          [:rindex, [1]], [:byteindex, [1]], [:byterindex, [1]], [:partition, [1]], [:rpartition, [1]], [:insert, ["a", "b"], [0, 1], [9, "b"]], [:each_line, [1]],
          [:lines, [1], [1, 2]], [:match, [], [1], ["a", 1, 2]], [:match?, [1]], [:=~, ["a"]], [:include?, [1]], [:casecmp, [1]], [:concat, [nil]], [:prepend, [1]],
          [:replace, [1]], [:[], [Foo.new], [Fé.new], ["a", 1], ["a", "b", "c"]], [:[]=, [Object, 1, 1], ["z", "b"], [9, "b"], [2..3, "b"], [/z/, "b"], [/a/, 2, "b"]],
          [:slice!, [Foo.new]], [:byteslice, ["a"]], [:bytesplice, [0], [0, 1, 2], [9, 1, "b"]], [:setbyte, [9, 1]], [:getbyte, ["a"]], [:upto, [1]], [:sum, ["a"]],
          [:unicode_normalize, [1]], [:to_i, [99]], [:unpack, [1]], [:force_encoding, [1], ["x"]], [:encode, [1], ["x"]], [:clamp, [1, 2]], [:upcase, [1, 2, 3, 4]]
        ])
refused("ab\xFF", [[:scrub, [1]], [:each_char, []], [:each_codepoint, []], [:sub, [/a/, "b"]], [:gsub, ["a", "b"]], [:split, [/a/]], [:tr, ["a", "b"]], [:strip, []]])
refused("\xFF\x00".dup.force_encoding("UTF-16LE"), [[:start_with?, ["a"]], [:index, ["a"]], [:sub, [/a/, "b"]], [:+, ["é"]], [:to_i, []], [:lines, ["a"]]])
refused("", [[:ord, []]])
refused(MATCH, [
          [:begin, ["x"], [9], [-1]], [:end, ["é"]], [:offset, [9]], [:byteoffset, [9]], [:[], ["x"], [:x], [:é], ["é".encode("ISO-8859-1")], [nil], [2**40], [2**70]],
          [:values_at, ["zz"]], [:deconstruct_keys, [1]], [:match, [Foo.new]], [:integer_at, [], [1, 2, 3], ["x"]]
        ])
refused(Regexp, [[:new, [1], []], [:union, [1]], [:last_match, ["a"]], [:escape, [1]]])
refused(/a/, [[:match, [], [1], ["a", 0, 1]], [:match?, [1]], [:=~, [1]]])

# A frozen receiver: the arity comes first.
%i[sub! gsub! slice! insert []= chomp! strip! << clear squeeze! tr!].each do |name|
  [[], ["a"], ["a", "b"], ["a", "b", "c", "d"]].each do |args|
    "é-a".freeze.public_send(name, *args)
    puts "#{name} #{args.size}: no error"
  rescue StandardError => e
    puts "#{name} #{args.size}: #{e.class}: #{e.message} #{e.message.encoding}"
  end
end
