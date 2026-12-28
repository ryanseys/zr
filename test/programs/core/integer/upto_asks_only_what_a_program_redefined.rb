# Integer#upto runs its loop with Integer's own succ and >, and calls the
# program's once it redefines them.
def try = (p yield) rescue puts("#{$!.class}: #{$!.message}")
try { 1.upto(3).size }
try { 1.upto(3.5).to_a }
try { 1.upto(1r).to_a }
try { (2**64).upto((2**64) + 2).to_a }
try { 1.upto("a") {} }
try { 1.upto(nil) {} }
try { 1.upto(3) { break _1 } }
try { e = 1.upto(2); [e.next, e.next, e.next] }
class Integer
  alias plain_succ succ
  def succ = (($calls ||= []) << :succ; plain_succ)
end
try { 1.upto(3).to_a }
p $calls
class Integer
  alias plain_greater >
  def >(other) = (($calls ||= []) << :>; plain_greater(other))
end
$calls = []
try { 1.upto(2) {} }
p $calls
