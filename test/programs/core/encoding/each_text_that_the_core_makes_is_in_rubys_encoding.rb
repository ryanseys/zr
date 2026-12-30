# ruby writes the form of an object with rb_sprintf, whose text is BINARY
# while it is ASCII, and other texts in US-ASCII or UTF-8.
require "stringio"

Point = Struct.new(:x)
Named = Struct.new(:x, keyword_init: true)
Pair = Data.define(:a, :b)
objects = {
  object: Object.new, class: Point, anonymous: Class.new, singleton: Point.singleton_class, module: Module.new, keywords: Named, data: Pair.new(1, 2),
  struct: Point.new(1), nil: nil, true: true, integer: 1, big: 2**70, float: 1.5, rational: 1r, complex: 1i, symbol: :a, quoted: :"a b", string: "a",
  array: [1], none: [], hash: { a: 1 }, range: 1..2, texts: "a".."b", regexp: /a/, match: "a".match(/a/), proc: proc {}, method: 1.method(:+),
  unbound: Integer.instance_method(:+), enumerator: [1].each, lazy: [1].lazy, sequence: 1.step(3), generator: Enumerator::Generator.new {},
  chain: [1].each + [2], product: Enumerator::Product.new([1]), time: Time.at(0).utc, error: RuntimeError.new("a"), empty: RuntimeError.new(""),
  system: Errno::ENOENT.new, signal: SignalException.new("INT"), number: SignalException.new(2), exit: SystemExit.new, throw: (throw :a rescue $!),
  encoding: Encoding::UTF_8, converter: Encoding::Converter.new("UTF-8", "EUC-JP"), group: ThreadGroup.new, mutex: Mutex.new, queue: Queue.new,
  random: Random.new(1), binding: binding, main: self, argf: ARGF, set: Set[1], weak: ObjectSpace::WeakMap.new, keys: ObjectSpace::WeakKeyMap.new,
  file: File.open(IO::NULL), io: IO.allocate, dir: Dir.new("/"), stat: File.stat("/"), string_io: StringIO.new, status: (`true`; $?),
  trace: TracePoint.new(:line) {}, buffer: IO::Buffer.new(4), location: caller_locations(0)[0], comparable: Comparable, gc: GC
}
texts = objects.flat_map { |name, object| [["#{name}.inspect", object.inspect], ["#{name}.to_s", object.to_s]] }
texts += {
  version: RUBY_VERSION, platform: RUBY_PLATFORM, description: RUBY_DESCRIPTION, engine: RUBY_ENGINE, revision: RUBY_REVISION,
  signame: Signal.signame(2), signals: Signal.list.keys[1], strftime: Time.now.strftime("%Y"), zone: Time.at(0).utc.zone, chr: 65.chr, radix: 10.to_s(2),
  join: [1, 2].join, format: format("%d", 1), base64: ["a"].pack("m"), pack: [1].pack("C"), utf8: [65].pack("U"), unpack: "a".unpack1("a"), dump: "a".dump,
  marshal: Marshal.dump(1), random_bytes: Random.bytes(1), pwd: Dir.pwd, basename: File.basename("a"), command: `echo a`, env: ENV["PATH"], argf_name: ARGF.filename,
  separator: File::SEPARATOR, path_separator: File::PATH_SEPARATOR, null: File::NULL, unicode: Encoding::UNICODE_VERSION, gc_option: GC::OPTS[0]
}.to_a
texts.group_by { |_, text| text.encoding }.sort_by { |encoding, _| encoding.name }.each do |encoding, group|
  puts "#{encoding}:", group.map(&:first).each_slice(8).map { |names| "  #{names.join(" ")}" }
end
p texts.select { |_, text| text.frozen? }.map(&:first)
# zr-test: needs fibers processes
