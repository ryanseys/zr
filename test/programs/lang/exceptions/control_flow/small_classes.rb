# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a return from an inlined loop runs the ensure clauses" do
  # The loop runs inline, and a `return` from its block runs the ensure
  # clauses outside the loop. They read the method's locals.
  def first_stop(stop)
    res = +"r"
    begin
      3.times do |i|
        return "early #{i}" if i == stop
        res << i.to_s
      end
      res
    ensure
      puts "ensure #{res}"
    end
  end
  p first_stop(1)
  p first_stop(9)

  def nested
    acc = []
    begin
      [1, 2].each do |a|
        begin
          [10, 20].each do |b|
            return acc if a == 2 && b == 20
            acc << a + b
          end
        ensure
          acc << :inner
        end
      end
    ensure
      acc << :outer
    end
  end
  p nested
end

part "abstract raise override return" do
  # A base method that always raises can have an override in a subclass that
  # returns a value. A call in value position gives the override's value.
  module Helper
    def self.find(t); t.to_s; end
  end
  class Base
    def self.table_name; raise "abstract"; end
    def self.lookup; Helper.find(table_name); end
  end
  class Article < Base
    def self.table_name; "articles"; end
    def self.lookup; 0; end
  end
  puts Article.lookup

  # instance method, two overrides of divergent types -> unified poly
  class Shape
    def area; raise "abstract"; end
    def describe; "area=#{area}"; end
  end
  class Sq < Shape
    def area; 4; end
  end
  class Nm < Shape
    def area; "n/a"; end
  end
  puts Sq.new.describe
  puts Nm.new.describe
end

part "next runs ensure" do
  r = []
  [1].each do |x|
    begin
      r << :begin
      next
      r << :nope
    ensure
      r << :ensure
    end
  end
  p r
  r2 = []
  [1, 2].each do |x|
    begin
      r2 << :outer_begin
      begin
        r2 << :inner_begin
        next if x == 1
      ensure
        r2 << :inner_ensure
      end
      r2 << :after
    ensure
      r2 << :outer_ensure
    end
  end
  p r2
  r3 = []
  begin
    [1].each do |x|
      r3 << :in
      next
    end
    r3 << :out
  ensure
    r3 << :ens
  end
  p r3
end

part "rescue" do
  # Test rescue/raise/ensure

  def safe_div(a, b)
    if b == 0
      raise "division by zero"
    end
    a / b
  end

  # Basic rescue
  begin
    result = safe_div(10, 2)
    puts result  # 5
  rescue
    puts "error"
  end

  # Rescue with exception
  begin
    result = safe_div(10, 0)
    puts result
  rescue => e
    puts e  # division by zero
  end

  # Ensure
  def with_ensure
    puts "start"
    raise "oops"
    puts "unreachable"
  rescue => e
    puts e  # oops
  ensure
    puts "cleanup"
  end
  with_ensure

  # Retry pattern
  attempts = 0
  begin
    attempts += 1
    raise "fail" if attempts < 3
    puts attempts  # 3
  rescue
    retry if attempts < 3
  end

  puts "done"
end

part "retry loop runs ensure exactly once not per attempt" do
  class Attempt
    def initialize
      @attempts = 0
    end
    def run
      begin
        @attempts += 1
        raise "fail" if @attempts < 3
        puts "succeeded after #{@attempts} attempts"
      rescue
        retry if @attempts < 3
      ensure
        puts "ensure ran, attempts=#{@attempts}"
      end
    end
  end
  Attempt.new.run
end

part "return from a rescue body still runs ensure exactly once" do
  class ReturnTester
    def m
      begin
        raise "x"
      rescue
        return "returned"
      ensure
        puts "ensure ran before return"
      end
    end
  end
  puts ReturnTester.new.m
end
