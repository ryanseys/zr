class Base < Struct
  def self.inherited(kind)
    super
    p [name, kind.superclass, (kind.members rescue $!.class)]
  end
end
p Base.new(:x, :y).members
class Fact < Data
  def self.inherited(kind)
    super
    p [name, kind.superclass, (kind.members rescue $!.class)]
  end
end
p Fact.define(:x).members
copy = Struct.new(:a).dup
p copy.members, copy.new(1).to_a
