def try = (p yield) rescue puts("#{$!.class}: #{$!.message}")
class Adds
  def initialize(into) = @into = into
  def marshal_dump = (@into << 1 if @into.size < 5; 3)
  def marshal_load(_) = nil
end
class Keys
  def initialize(into) = @into = into
  def marshal_dump = (@into[@into.size] = 1; 3)
  def marshal_load(_) = nil
end
class Holds
  def initialize = (@first = Gives.new(self); @last = 1)
end
class Gives
  def initialize(to) = @to = to
  def marshal_dump = (@to.instance_variable_set(:@more, 1); 3)
  def marshal_load(_) = nil
end
class Takes < Gives
  def marshal_dump = (@to.remove_instance_variable(:@last); 3)
end
class Loses
  def initialize = (@first = Takes.new(self); @last = 1)
end
try { list = []; list << Adds.new(list); Marshal.dump(list).bytesize }
try { hash = {}; hash[:a] = Keys.new(hash); Marshal.dump(hash) }
try { Marshal.dump(Holds.new) }
try { Marshal.dump(Loses.new) }
