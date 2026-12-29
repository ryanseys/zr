# Instance variables of classes and modules: in `def self.x`, `class <<
# self`, blocks in them, the class body, and with an accessor.
class Settings
  @level = 1
  @names = %w[a b]
  @level += 1

  class << self
    attr_accessor :level, :mode

    def names = @names

    def add(name)
      @names << name
      @count = (@count || 0) + 1
    end

    def each_name = @names.each { |n| yield n, @level, @count }

    def forget = remove_instance_variable(:@count)

    def count? = defined?(@count)
  end

  def self.reset(level: 0)
    @level = level
    @names = []
    @mode = nil
    [@level, @names, @mode, @nothing]
  end

  def level = @level
end

class Child < Settings
  @level = 50
end

p Settings.level, Settings.names, Settings.mode, Settings.count?
Settings.add("c")
Settings.add("d")
Settings.each_name { |*row| p row }
p Settings.count?, Settings.forget, Settings.count?
p Settings.new.level, Child.level, Child.mode, Child.names
Child.level += 1
p [Settings, Child].map(&:level)
p Settings.instance_variables, Child.instance_variables
p Child.reset(level: 7), Settings.reset
p [Settings, Child].map(&:level)
p Settings.instance_variables, Child.instance_variables

copy = Settings.dup
copy.level = :copy
p copy.level, Settings.level, copy.instance_variables

# Many names, so the table of the class grows.
class Settings
  class << self
    def fill(n) = n.times { |i| instance_variable_set(:"@v#{i}", i) }

    def late = @late ||= [@v0, @v19, @v39, @v40]
  end
end
Settings.fill(40)
p Settings.late, Settings.late.equal?(Settings.late), Child.late
p Settings.instance_variables.size

module Tools
  @cache = {}
  def self.fetch(k) = @cache[k] ||= yield

  def self.size = @cache.size
end
p Tools.fetch(:a) { 1 }, Tools.fetch(:a) { 2 }, Tools.fetch(:b) { 3 }, Tools.size

# A singleton method of an object that is not a class.
o = Object.new
def o.set(v) = @v = v

def o.get = @v
p o.get, o.set(3), o.get, o.instance_variables

Settings.freeze
[-> { Settings.level = 3 }, -> { Settings.reset }, -> { Settings.add("x") }].each do |write|
  write.call
rescue => e
  puts "#{e.class}: #{e.message}"
end
p Settings.level, Settings.names
