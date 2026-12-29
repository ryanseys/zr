# An iterator that a continuation brings back after it returned raises
# "... reentered", as CRuby's iterators do when their hidden state is gone.
# The load warning names the extension's own file, which differs.
verbose, $VERBOSE = $VERBOSE, nil
require "continuation"
$VERBOSE = verbose

def reenter(name)
  cont = nil
  n = 3
  e = nil
  begin
    yield -> { callcc { |k| cont = k } unless cont }
  rescue => e
  end
  n -= 1
  cont.call if n > 0
  p [name, e.class, e&.message]
end

reenter(:permutation) { |mark| [1, 2, 3].permutation { mark.call } }
reenter(:combination) { |mark| [1, 2, 3].combination(2) { mark.call } }
reenter(:repeated_permutation) { |mark| [1, 2, 3].repeated_permutation(2) { mark.call } }
reenter(:repeated_combination) { |mark| [1, 2, 3].repeated_combination(2) { mark.call } }
reenter(:product) { |mark| [1, 2].product([3, 4]) { mark.call } }
reenter(:sort_by) { |mark| (1..3).each_entry.sort_by { |n| (mark.call; n) } }
reenter(:min) { |mark| [3, 1, 2].min(2) { |a, b| (mark.call; a <=> b) } }
reenter(:max_by) { |mark| [3, 1, 2].max_by(2) { |n| (mark.call; n) } }
reenter(:hash) { |mark| { 1 => 2 }.each { mark.call } }
class Hooked
  def marshal_dump = ($mark.call; 1)
  def marshal_load(_) = $mark.call
end
$mark = -> {}
bytes = Marshal.dump([Hooked.new])
reenter(:dump) { |mark| ($mark = mark; Marshal.dump([Hooked.new])) }
reenter(:load) { |mark| ($mark = mark; Marshal.load(bytes)) }
reenter(:proc) { |mark| ($mark = -> {}; Marshal.load(bytes, ->(v) { (mark.call; v) })) }

o = Object.new
def o.to_ary = callcc { |k| @cont = k; [1, 2, 3] }
e = nil
begin
  p [10, 20, o, 30, o, 40].flatten
rescue => e
else
  o.instance_eval { @cont }.call
end
p [e.class, e.message]

p [1, 2].product([3, 4])
p [1, 2, 3].permutation(2).to_a.size
