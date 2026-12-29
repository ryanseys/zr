# A block that instance_exec, instance_eval or class_eval runs has an image of
# its Proc on the stack, never a cell. A cell that gets old during the call
# would keep the address of its caller's scope, which is on the stack too, and
# the next minor collection would read it after the caller returned.
def deep(depth)
  a = b = c = d = "x#{depth}"
  return GC.start(full_mark: false) if depth.zero?

  deep(depth - 1)
  [a, b, c, d].size
end

def exec_under(collections)
  scope = Object.new
  Object.new.instance_exec(1) do |n|
    collections.times { GC.start }
    [n, scope.class]
  end
end

def class_under(collections)
  scope = "s"
  Class.new { class_eval { collections.times { GC.start }; define_method(:scope) { scope } } }.new.scope
end

6.times do |collections|
  p exec_under(collections), deep(40)
  p class_under(collections), deep(40)
end

# A Proc that such a block makes keeps the self and the scope.
kept = "abc".instance_eval { x = 1; proc { [self, x += 1] } }
GC.start
p deep(40), kept.call, kept.call
