# A TracePoint and ObjectSpace see the `new` of a class whose objects the
# runtime makes with one call.
require "objspace"

Point = Struct.new(:x, :y)
Coord = Data.define(:x, :y)
Bare = Class.new

def point = Point.new(1, 2)
def coord = Coord.new(1, 2)
def bare = Bare.new
def all = [point, coord, bare]

all
events = []
trace = TracePoint.new(:c_call, :c_return) { |t| events << [t.event, t.defined_class, t.method_id] }
trace.enable { all }
events.each { |e| p e }

all
made = ObjectSpace.trace_object_allocations { all }
made.each do |o|
  p [ObjectSpace.allocation_class_path(o), ObjectSpace.allocation_method_id(o), ObjectSpace.allocation_sourceline(o)]
end
all.each { |o| p ObjectSpace.allocation_sourceline(o) }

seen = []
trace = TracePoint.new(:call, :c_call) { |t| seen << t.method_id }
trace.enable
point
trace.disable
p seen
