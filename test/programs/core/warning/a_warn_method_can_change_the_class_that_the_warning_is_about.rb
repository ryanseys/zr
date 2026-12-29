# Warning.warn of the program runs in the middle of the assignment of a
# constant, of a def or of an alias. It can add so many constants and
# methods to that class that the tables of both move.
def Warning.once
  return if @busy

  begin
    @busy = true
    yield
  ensure
    @busy = false
  end
end

def Warning.tell(message) = puts("warned: #{message.lines.first[/warning: .*/]}")

$added = 0
$owner = Object
def Warning.warn(message, category: nil)
  once do
    tell(message)
    300.times do
      $added += 1
      $owner.const_set("C#{$added}", $added)
      $owner.define_method("m#{$added}") { 1 }
    end
  end
end

X = 1
X = 2
p X
class K
  Y = 1
  def m = 1
  def other = :other
end
$owner = K
$VERBOSE = true
class K
  Y = 2
  def m = 2
  def object_id = 5
  alias_method :other, :m
  remove_method :other
  private_constant :Y
end
p K.new.m, K.new.object_id, K.instance_methods(false).size, K.constants.size
p K.const_get(:C301), K.new.m301

# It can also define the method that comes next.
class L
  def m(a) = a + 1
  def other = :other
end
def Warning.warn(message, category: nil)
  once do
    L.define_method(:extra) { |a = 5| [:extra, a, self.class] }
    L.alias_method(:extra2, :other)
  end
end
class L
  def m(a) = a * 2
end
p L.new.m(4), L.new.extra, L.new.extra(6), L.new.extra2, L.new.send(:extra, 7)

# The deprecations of `alias` come after the search for the method.
Warning[:deprecated] = true
def Warning.warn(message, category: nil)
  once do
    tell(message)
    300.times { |i| $owner.define_method("#{$prefix}#{i}") { i } }
    $owner.remove_method($gone) if $gone
  end
end
class Object
  def from_object = :from_object
end
$prefix = "o"
$owner = Object
module M
  alias copied from_object
end
p Object.new.extend(M).copied

module Front
  def m = [:front, super]
end
class P
  def m = :m
  prepend Front
end
$prefix = "f"
$owner = Front
class P
  alias copied m
end
p P.new.copied, P.new.f299
$gone = :m
begin
  P.alias_method(:again, :m)
rescue NameError => e
  p e.message
end
p P.new.m
