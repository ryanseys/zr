# A class variable of Object is toplevel access for code whose scope is
# the toplevel's, and `defined?` finds it there, also in a string.
p defined?(@@oo)
p eval("defined?(@@oo)")
class Object; @@oo = 1; end
p defined?(@@oo)
p eval("defined?(@@oo)")
begin; @@oo; rescue RuntimeError => e; p e; end
begin; eval("@@oo"); rescue RuntimeError => e; p e; end
begin; @@oo = 2; rescue RuntimeError => e; p e; end
def m = defined?(@@oo)
p m
class << self
  p defined?(@@oo)
  begin; @@oo; rescue RuntimeError => e; p e; end
end
p "x".instance_eval { defined?(@@oo) }
p "x".instance_eval("defined?(@@oo)")
p String.class_eval("defined?(@@oo)")
p String.class_eval("@@oo")
p(begin; "x".instance_eval("@@oo"); rescue => e; e; end)
# zr-test: needs macos linux
