# zr-test: runtime
# A struct can have more members than fit in the cell of an object. Each
# member reads and writes the same by its method, its name and its index,
# before and after the object gets instance variables, and through copies,
# Marshal and collections.

[1, 5, 29, 30, 31, 32, 60, 90].each do |count|
  names = Array.new(count) { |i| :"m#{i}" }
  klass = Struct.new(*names)
  Object.const_set(:"Wide#{count}", klass)

  empty = klass.new
  p [count, empty.size, empty.to_a.uniq, empty.to_a.size]

  s = klass.new(*names.each_index.map { |i| "v#{i}" })
  p names.each_with_index.all? { |name, i| s[i] == "v#{i}" && s[name] == "v#{i}" && s.public_send(name) == "v#{i}" }

  s.instance_variable_set(:@own, "first")
  s.instance_variable_set(:@other, "second")
  names.each_with_index { |name, i| s.public_send(:"#{name}=", "w#{i}") if i.odd? }
  p s.to_a.each_with_index.all? { |v, i| v == (i.odd? ? "w#{i}" : "v#{i}") }
  p s.instance_variables, s.instance_variable_get(:@own), s.instance_variable_get(:@other)

  GC.start
  copy = s.dup
  p copy == s, copy.eql?(s), copy.hash == s.hash, copy.instance_variables, copy.instance_variable_get(:@other)
  copy[count - 1] = "changed"
  p copy == s, s[count - 1], copy[-1], copy.public_send(names.last)
  p s.remove_instance_variable(:@own), s.instance_variables, s.to_a.size, s[count - 1]

  frozen = s.clone(freeze: true)
  begin
    frozen[count - 1] = 1
  rescue FrozenError => e
    puts e.message.sub(/#<struct .*/m, "...")
  end
  begin
    frozen.public_send(:"#{names.last}=", 1)
  rescue FrozenError => e
    puts e.message.sub(/#<struct .*/m, "...")
  end

  loaded = Marshal.load(Marshal.dump(s))
  p loaded == s, loaded.instance_variables, loaded.members == names
  p s.to_h.size, s.each_pair.to_a.last, s.values_at(0, -1), s.inspect.size

  begin
    klass.new(*Array.new(count + 1, 0))
  rescue ArgumentError => e
    puts e.message
  end
end

# A subclass has the members too, and its objects have instance variables of
# their own class's `initialize`.
class Wider < Wide60
  attr_accessor :note

  def initialize(*values)
    super
    @note = "from initialize"
    @extra = size
  end
end

w = Wider.new(*(1..60))
p w.m0, w.m29, w.m30, w.m59, w.note, w.instance_variables
w.m59 = w.note = :last
p w.m59, w.note, w.to_a.sum { |v| v.is_a?(Integer) ? v : 0 }
p Wider.allocate.to_a.compact, Wider.allocate.note

wide_data = Data.define(*Array.new(40) { |i| :"d#{i}" })
d = wide_data.new(*(1..40))
p d.d0, d.d29, d.d30, d.d39, d.frozen?, d.to_h.size
p wide_data.new(**d.to_h) == d, d.with(d39: 0).d39, d.with(d39: 0) == d
begin
  wide_data.new(*(1..39))
rescue ArgumentError => e
  puts e.message
end
