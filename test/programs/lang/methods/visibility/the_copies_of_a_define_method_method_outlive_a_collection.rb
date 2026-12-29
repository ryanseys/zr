# A method that define_method makes keeps a record of its class for its
# body, made at the first call. The copies of the method have one of their
# own: on the singleton class for module_function, in a subclass for a
# change of the visibility, and in a Method. All of them are older here
# than the first call. The full collection at the end reads each record.
module Tools
  LEVEL = 7
  module_function

  define_method(:level) { |by| [LEVEL * by, self] }
end

class User
  include Tools
  def use(by) = level(by).first
end

class Open < User
  public :level
end

user = User.new
open = Open.new
bound = user.method(:level)
alone = Tools.instance_method(:level).bind(open)
4.times { GC.start }

GC.stress = 1 # a minor collection at each allocation
all = 3.times.map do |i|
  [Tools.level(i), user.use(i), open.level(i).first, bound.call(i).first, alone.call(i).first]
end
GC.start
GC.stress = false
p all
p bound.unbind == Tools.instance_method(:level), open.level(1).last.equal?(open)
