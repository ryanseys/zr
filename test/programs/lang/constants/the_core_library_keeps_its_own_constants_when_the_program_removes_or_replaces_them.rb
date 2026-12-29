# ruby's C keeps its classes in variables, so a program that gives
# ArgumentError another value, or removes Struct, changes nothing for the
# core's own methods.
ANY = Exception
TOP = Object
PAIR = Struct.new(:a, :b)
GROUP = Set
CLOCK = Time
WARNER = Warning
DUMPER = Marshal
KLASS = Class
NUMBER = method(:Integer)
NAMES = %i[
  ArgumentError TypeError NotImplementedError FrozenError IndexError KeyError NameError NoMethodError RangeError
  FloatDomainError ZeroDivisionError Thread Fiber Process Encoding Comparable Enumerable Struct Set Rational Complex
  Regexp MatchData Range Hash Random Marshal Method UnboundMethod Proc Binding Enumerator ObjectSpace GC Warning File
  Dir IO Time Signal Errno Math StopIteration LocalJumpError FiberError ThreadError EncodingError IOError EOFError
  RegexpError UncaughtThrowError Data TracePoint Exception StandardError RuntimeError Integer Float String Symbol Array
  NilClass TrueClass Module Class Kernel BasicObject RUBY_VERSION ENV ARGF TOPLEVEL_BINDING
].freeze

module Plus
  refine(TOP) { def refined = :refined }
end

def try(name)
  result = begin
    yield
  rescue ANY => e
    "#{e.class}: #{e.message[0, 80]}"
  end
  puts "  #{name}: #{result.inspect}"
end

def everything
  try("first") { [1].first(-1) }
  try("a type") { [1].first("x") }
  try("frozen") { "a".freeze << "b" }
  try("index") { [1].fetch(9) }
  try("key") { { a: 1 }.fetch(:b) }
  try("name") { nope }
  try("no method") { 5.nope }
  try("zero") { 1 / 0 }
  try("nan") { (0.0 / 0).to_i }
  try("bignum") { [1] * (1 << 70) }
  try("throw") { throw :nothing }
  try("catch") { catch(:a) { throw :a, 7 } }
  try("raise") { raise "boom" }
  try("a keyword") { def key(a:) = a; key }
  try("an argument") { def one(a) = a; one }
  try("lines") { "a\nb".lines }
  try("regexp") { "abc"[/b/] }
  try("bad regexp") { "abc".match?("(") }
  try("rational") { 3.to_r + 0.5.to_r }
  try("complex") { 1.to_c * 2 }
  try("format") { format("%d", "x") }
  try("format a float") { "%.3f" % 1.5 }
  try("sort") { [3, 1].sort }
  try("sort of two types") { [3, "a"].sort }
  try("inspect") { [1, "a", :b, nil, 1.5, { a: 1 }, 1..2].inspect }
  try("encode") { "é".encode("ISO-8859-1").bytes }
  try("no such character") { "é".encode("US-ASCII") }
  try("pack") { [1].pack("N") }
  try("pack of a String") { ["a"].pack("N") }
  try("clamp") { 1.clamp(2, 3) }
  try("clamp the wrong way") { 1.clamp(3, 2) }
  try("a step") { [1, 2, 3, 4][(0..).step(2)] }
  try("a slice") { [1, 2, 3].each_slice(2).to_a }
  try("lazy") { (1..3).lazy.map { it * 2 }.to_a }
  try("a struct") { PAIR.new(1, 2).inspect }
  try("a set") { GROUP.new([1, 2]).inspect }
  try("marshal") { DUMPER.load(DUMPER.dump([1, "a", { b: 2.5 }, PAIR.new(1, 2)])) }
  try("marshal a set") { DUMPER.load(DUMPER.dump(GROUP[3])) }
  try("a time") { CLOCK.at(0).utc.inspect }
  try("a number") { [NUMBER.("12"), NUMBER.("zz")] }
  try("a method") { method(:puts).arity }
  try("a full message") { ANY.new("a").full_message(highlight: false) }
  try("a constant that is missing") { TOP.const_get(:Nope) }
  try("a warning") { WARNER.warn("a warning\n") }
  try("the warning of a second value") { 2.times { |i| TOP.const_set(:TWICE, i) } && TOP.send(:remove_const, :TWICE) }
  try("a new class") { KLASS.new { def initialize = @a = 1 }.new.inspect[/ .*/] }
end

puts "replaced"
$VERBOSE = nil
NAMES.each { |name| TOP.const_set(name, 5) }
$VERBOSE = false
$stderr = $stdout
everything
puts "removed"
NAMES.each { |name| TOP.send(:remove_const, name) }
everything
using Plus
p TOP.new.refined

# A constant that the program puts in a class of the core is in front of
# the core's own only for the program.
5.class.class_eval do
  const_set(:Rational, 1)
  const_set(:Comparable, 2)
  const_set(:ZeroDivisionError, 3)
end
try("in front") { [3.to_r, 5.clamp(1, 2), 5.class::Rational] }
try("in front of an error") { 1 / 0 }
