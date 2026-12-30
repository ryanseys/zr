# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "lifted block class method self cls" do
  # A class method that carries the receiving class must still carry it into a
  # lifted block: a sibling class-method call there used an identifier the
  # proc's signature does not have.
  class Base
    def self.dispatch(a)
      "#{name}:#{a}"
    end

    def self.tag
      "#{name}!"
    end

    def self.run(specs)
      out = []
      f = proc { |spec| out << dispatch(spec) }
      specs.each(&f)
      out << name
      out
    end

    def self.no_captures
      g = proc { tag }
      g.call
    end

    def self.each_tagged(xs)
      seen = []
      k = proc { |v| seen << tag }
      xs.each(&k)
      seen
    end
  end

  class Sub < Base
  end

  p Base.run(["a", "b"])
  p Sub.run(["c"])
  p Base.no_captures
  p Sub.no_captures
  p Base.each_tagged([1, 2])
  p Sub.each_tagged([3])
end

part "method params destructure" do
  # METHOD params destructure too, not just block params.
  #
  # `r##"..."##`: the body contains `"#{a}`, which would close an `r#"..."#`.

  def pair((a, b)) = "#{a}-#{b}"
  puts pair([1, 2])
  def nested((a, (b, c))) = [a, b, c]
  p nested([1, [2, 3]])
  def mixed(x, (y, z)) = [x, y, z]
  p mixed(1, [2, 3])
end

part "proc parameters lambda keyword forces the reporting view" do
  # `parameters(lambda:)` forces the view: true reports plain positionals as
  # :req, false as :opt, nil follows the receiver. A defaulted positional
  # stays :opt in every view; a bound method's to_proc keeps the method arity.

  p proc { |x, y| }.parameters(lambda: true)
  p ->(x, y) { }.parameters(lambda: false)
  p proc { |x, y = 1| }.parameters(lambda: true)
  p proc { |x| }.parameters(lambda: nil)
  p lambda { _1 }.parameters
  def greet(name); end
  gp = method(:greet).to_proc
  p [gp.arity, gp.lambda?]
end
