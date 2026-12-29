# A `case` with class arms keeps the arm of each class that it saw. It
# selects the right one for any number of classes, also after a change of
# an arm's `===`.
bases = Array.new(5) { Class.new }
classes = Array.new(600) { |i| Class.new(bases[i % 5]) }
A, B, C, D, E = bases

def arm(v)
  case v
  when A then :a
  when B, C then :b_or_c
  when Integer, Float then :number
  when D then :d
  when String then :string
  else :other
  end
end

objects = classes.map(&:new)
[1, 20, 33, 100, 600].each do |n|
  3.times { p objects.first(n).map { |o| arm(o) }.tally }
end
p objects.each_with_index.all? { |o, i| arm(o) == %i[a b_or_c b_or_c d other][i % 5] }
p [1, 2.5, "s", nil, :sym, 1r, E.new].map { |v| arm(v) }

class << C
  def ===(other) = other.is_a?(E)
end
2.times { p objects.map { |o| arm(o) }.tally }
B.define_singleton_method(:===) { |other| Integer === other }
2.times { p objects.map { |o| arm(o) }.tally, arm(1) }
Object.send(:remove_const, :D)
D = E
2.times { p objects.map { |o| arm(o) }.tally }
