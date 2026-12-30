# The compiler's classes are in no ObjectSpace walk, no subclasses list
# and no hook of the program. Nor are the objects that it makes and keeps.
objects = lambda do
  GC.start
  [Array, Hash, String].map { |k| ObjectSpace.each_object(k).count }
end
kept = objects.call
added = []
Object.define_singleton_method(:inherited) { |k| added << k.name; super(k) }
Module.define_method(:method_added) { |m| added << m if Integer == self }
before = ObjectSpace.each_object(Class).count
subclasses = Object.subclasses.size
eval("class Mine; end")
p ObjectSpace.each_object(Class).count - before, Object.subclasses.size - subclasses, added
p objects.call.zip(kept).map { |now, earlier| now - earlier < 100 }
