# CRuby's C functions call each other directly. So a method that a program
# puts in a subclass, a module or a reopened core class under the name of a
# core method runs in no other core method, except for the names that C
# itself sends (`to_s`, `==`, `<=>`, an Enumerable's `each`, ...).
def t(name)
  puts "#{name}: #{yield.inspect}"
rescue Exception => e
  puts "#{name}: #{e.class}: #{e.message}"
end

class Text < String
  def size = 98
  def length = "l"
  def bytesize = "b"
  def encoding = Encoding::UTF_16LE
  def valid_encoding? = false
  def to_sym = 5
  def dup = 5
  def b = nil
  def empty? = true
  def [](*) = 7
  def getbyte(*) = 300
  def each_char = nil
end
text = Text.new("abc")
t("sub") { ["xabcx".sub(text, "y"), "abcabc".gsub(text, "z"), "abcabc".partition(text), "abcabc".byterindex(text)] }
t("tr") { ["xabcx".tr(text, "y"), "xabcx".delete(text), "xabcx".count(text), "xabcx".split(text), "xabcx".delete_suffix(text)] }
t("pad") { [text.center(7), "x".center(7, text), "xabcx" + text, text * 2, text.reverse, text.succ] }
t("format") { ["%s|%5s" % [text, text], [text, text].join("-"), [text].pack("a5"), text.unpack("C*"), File.join(text, text)] }
t("parse") { [Integer(Text.new("12")), Float(Text.new("12.5")), File.basename(Text.new("/a/b.rb"), Text.new(".rb"))] }
t("code") { [eval(Text.new("1 + 1")), :"#{text}", { text => 1 }["abc"], (Text.new("a")..Text.new("c")).to_a] }
t("names") { [Object.new.instance_variable_get(Text.new("@a")), [1].enum_for(Text.new("each")).to_a, Thread.current[text], Struct.new(:abc).new(5)[text]] }
t("trace_var") { [trace_var(Text.new("$traced")) { }, untrace_var(Text.new("$traced")).size] }
t("text sizes") { [text.each_byte.size, text.each_grapheme_cluster.size] }

class List < Array
  def size = "s"
  def length = 98
  def [](*) = 7
  def first(*) = 8
  def shift(*) = 5
  def pop(*) = 5
  def empty? = true
  def dup = 5
  def each = self
  def map = nil
  def flatten(*) = 3
  def frozen? = true
end
list = List.new([3, 1, 2])
t("add") { [[1] + list, list + [1], list.sort, list.concat(list), [1, 2].zip(list), [1, 2].product(list)] }
t("set") { [[1, 2, 3] & list, [1, 2, 3] - list, list.rotate, list.max, list.sum, list.hash == [3, 1, 2, 3, 1, 2].hash] }
t("splat") { ["%d %d %d" % List.new([1, 2, 3]), [4, 5].push(*list), (a, b = list; [a, b]), Hash[List.new([List.new([1, 2])])]] }
t("inspect") { [list, list.pack("C*"), list.sort_by { |x| x }, [[1, list]].flatten] }
t("list sizes") { [list.each_index.size, list.select.size, list.permutation.size] }
t("list slices") { list.each_slice(1).size }

class Table < Hash
  def [](key) = 5
  def []=(key, value); end
  def store(*) = 5
  def fetch(*) = 3
  def key?(*) = true
  def size = "z"
  def each = nil
  def keys = nil
  def values = 1
  def empty? = true
  def dup = nil
end
table = Table.new.merge!({ a: 1, b: 2 })
def keywords(**all) = all
t("hash") { [table, { c: 3 }.merge(table), table.merge({ c: 3 }), table == { a: 1, b: 2 }, table.to_h, keywords(**table)] }
t("search") { [table.select { |_, v| v == 1 }, table.sort, table.invert, table.dig(:a), table.to_proc.call(:a), "%{a}" % table] }
t("gsub") { ["ab".gsub(/[ab]/, Table["a", 1]), table.transform_values { |v| v + 1 }, table.each_key.size] }

class Span < Range
  def begin = 100
  def end = 200
  def size = "s"
  def count = "c"
  def step(*) = 9
end
span = Span.new(1, 3)
t("range") { [span.to_a, [1, 2, 3, 4, 5][span], "abcdef"[span], span, span == (1..3), rand(Span.new(1, 1)), span.reverse_each.size] }

# `search` is no method of ruby's Regexp, but zr's core has a helper of
# that name.
class Regexp
  def search(*) = 1
end
class Pattern < Regexp
  def source = 5
  def options = 7
end
t("regexp") { ["abc".partition(/b/), "abc".scan(Pattern.new("b")), Regexp.union(Pattern.new("b"), "c"), /#{Pattern.new("b")}/] }

Row = Struct.new(:size, :members, :values, :to_h, :each, :hash, :frozen?, :is_a?, :class)
row = Row.new(*1..9)
t("struct") { [row, row == Row.new(*1..9), row.dup, row.values_at(0, 1), row.deconstruct_keys([:size]), (row[0] = 11)] }
t("members") { [row.each_pair.size, row.select { |x| x == 3 }, row.filter_map { |x| x }.size, Marshal.load(Marshal.dump(row)) == row] }
Point = Data.define(:size, :to_h, :hash, :members)
point = Point.new("x", 2, 3, 4)
t("data") { [point, point.with(size: 3), point.deconstruct_keys(nil), point.eql?(point.dup), Marshal.load(Marshal.dump(point))] }

# An exception, whatever its class answers.
def raised(error, *)
  raise error, *
rescue Exception => e
  [e.class, e.message, e.cause.class]
end
class Traced < StandardError
  attr_accessor :backtrace, :backtrace_locations, :name, :cause
end
t("backtrace") { [raised(Traced, "a"), Traced.new("a").exception("b").message] }
class Untraced < StandardError
  def set_backtrace(*) = raise("no")
end
t("set_backtrace") { raised(Untraced, "a") }
class Silent < StandardError
  private def backtrace = raise("no")
end
t("private backtrace") { raised(Silent, "a") }

# A class with names of Kernel's own, and code that eval and patterns make.
class Loud
  def raise(*) = :raise
  def format(*) = :format
  def block_given? = :given
  def require(*) = :require
  def is_a?(*) = raise
  def frozen? = 7
  def go = [raise, format("%d", 1), eval("block_given?"), require("nothing"), Integer("z", exception: false)]
end
t("own names") { Loud.new.go }
t("own questions") { [[Loud.new].flatten.size, (case Loud.new; in Loud then 1; end), "#{Loud.new}"[0, 7]] }
module Shadows
  Regexp = Encoding = Kernel = String = Array = Hash = NilClass = nil
  def self.go(x) = [/#{x}/, __ENCODING__, (case [1, { a: x }]; in [Integer, { a: }] then a; end), "#{x}!", eval("[*x, **{}]")]
end
t("own constants") { Shadows.go("a") }

# The names that C does send: the program's own method runs.
class Sign < Numeric
  def initialize(n) = @n = n
  def >(other) = @n > other
  def <(other) = @n < other
  def <=>(other) = Sign.new(@n <=> other)
end
class Tags < Array
  def +(other) = Tags.new(super).unshift(:tag)
  def fetch(i) = super - 1
end
sign = proc { |a, b| Sign.new(a <=> b) }
t("signs") { [[3, 1, 2].max(&sign), [3, 1, 2].minmax(&sign), [3, 1, 2].sort(&sign), (1..3).each_entry.min(2, &sign), [1, 2, 3].bsearch { |x| Sign.new(2 - x) }] }
t("sum") { [[[1], [2]].sum(Tags.new), [[1], [2]].each_entry.sum(Tags.new), Tags.new([5, 6]).fetch_values(1, 0)] }
class Down < Range
  def reverse_each = yield(50)
end
class Few < Set
  def each = yield(7)
  def include?(_) = true
end
t("walks") { [Down.new(1, 3).max(2), Few.new([1, 2]).map { |x| x }, Few.new([1]) <= Set[1, 2], Set[7] === 7, Few.new([1]).disjoint?([9])] }
class Name < String
  def eql?(other) = other == "k"
  def hash = "k".hash
end
class Pair < Array
  def eql?(other) = other.is_a?(Array)
  def hash = [0].hash
end
t("keys") { [{ "k" => 1 }[Name.new("other")], { Name.new("z") => 2 }["k"], { [0] => 3 }[Pair.new([4])], { "a" => 1, Name.new("a") => 2 }.size] }
class Coy
  def to_str = "coy"
  def to_ary = [1, 2]
  def respond_to?(name, all = false) = !%i[to_str to_ary].include?(name) && super
end
t("respond_to?") { [[[Coy.new]].flatten.size, (a, b = Coy.new; b), ("a" + Coy.new rescue $!.class), (File.join(Coy.new) rescue $!.class)] }
