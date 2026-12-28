def try = (p yield) rescue puts("#{$!.class}: #{$!.message}")
object = Object.new
def object.inspect = "object"
begin
  object.singleton_method("no_such_name")
rescue NameError => e
  p e.name, e.name.class, e.receiver.equal?(object)
end
module Shout
  refine(String) { def shout = upcase + "!" }
end
using Shout
try { String.instance_method(:shout).owner.class }
try { Class.new(String) { define_method(:loud, String.instance_method(:shout)) }.new("a").loud }
try { Class.new { define_method(:loud, String.instance_method(:shout)) } }
module Says
  def say = [:says, (super rescue :none)]
end
first = Class.new { include Says }
second = Class.new(first) { prepend Says }
p second.new.say, Says.instance_method(:say).bind_call(second.new)
