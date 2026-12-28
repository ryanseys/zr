# encoding: utf-8
# The one frozen String of a text and an encoding: two texts with the same
# bytes and other encodings are two Strings.
mac = "abc".dup.force_encoding("UTF8-MAC")
p (-mac).encoding, (-"abc").encoding, (-"abc").equal?(-mac)
mac = "h\u00e9".dup.force_encoding("UTF8-MAC")
p (-mac).encoding, (-"h\u00e9").encoding, "h\u00e9".freeze.equal?(-"h\u00e9")
ascii = "abc".encode("US-ASCII")
p (-ascii).encoding, (-ascii).equal?(-"abc"), (-ascii).equal?(-"abc".encode("US-ASCII"))

# `defined?` returns shared US-ASCII Strings.
def kinds(local) = [defined?(local), defined?(@unset), defined?(String), defined?(puts), defined?(@other = 1), defined?(yield)]
p kinds(1), kinds(1).map { |kind| kind&.encoding }
p kinds(1).zip(kinds(1)).all? { |one, two| one.equal?(two) }, kinds(1).compact.all?(&:frozen?)

# A symbol's name is shared too, and so is a String key.
name = :foo.name
p (-name).equal?(name), name.encoding, name.equal?(-"foo")
one = { "ab" + "cd" => 1 }
two = {}
two["abc" + "d"] = 2
p one.keys[0].equal?(two.keys[0]), two.keys[0].equal?(-"abcd"), two.keys[0].frozen?

# A subclass and a String with an instance variable are not the shared one.
class Text < String; end
text = Text.new("abcd")
p (-text).equal?(-"abcd"), (-text).class
marked = "ab" + "cd"
marked.instance_variable_set(:@mark, 1)
p (-marked).equal?(-"abcd"), (-marked).instance_variables
keyed = {}
keyed[marked] = 1
p keyed.keys[0].equal?(-"abcd"), keyed.keys[0].frozen?, marked.frozen?
