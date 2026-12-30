# ruby's C makes an object, the Float of an Integer and the text of a
# Symbol with no send, so the core goes on as before when a program
# replaces `Class#new`, `Integer#to_f` and `Symbol#to_s`.
Pair = Struct.new(:a, :b)
class Class
  def new(...) = 42
end

class Integer
  def to_f = nil
end

class Symbol
  def to_s = nil
end

p Object.new, Pair.new(1, 2), Pair[3], Struct.new(:c)[5], Data.define(:d).new(d: 6), Pair.method(:[])
p [1, 2].lazy.map { |x| x + 1 }.to_a, ([1].each + [2]).to_a, 1.step(10, 3).to_a, Set[1], Time.at(0).utc, "a b".split(/ /)
p 1.fdiv(3), (2**70).fdiv(3), Rational(1, 2).fdiv(2), 1.0.step(2, 0.5).to_a, (1.0..2).step(0.5).to_a, [1, 0.5].sum, 5.divmod(2.0)
p Regexp.escape(:"a.b"), Regexp.escape(:a).frozen?, /b/.match?(:abc), /b/ === :abc, binding.local_variable_set(:z, 1), %i[b a].sort
p eval("[1, 2].map { it + 1 }"), Marshal.load(Marshal.dump([Pair[1], 1.5, :s]))
begin
  raise ArgumentError, "x"
rescue ArgumentError => e
  p e
end
