# A TracePoint sees the `new` of each class at a site that has made
# objects of several classes.
One = Data.define(:x)
Two = Data.define(:x)
Three = Data.define(:x)

def made(klass) = klass.new(1)

made(One)
made(Two)
made(Three)
events = []
trace = TracePoint.new(:c_call, :c_return) { |t| events << [t.event, t.defined_class, t.method_id] }
trace.enable do
  made(One)
  made(Two)
  made(Three)
end
events.each { |e| p e }
