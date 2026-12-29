# The default visibility of a class body is for the methods that the body
# itself makes: with `def`, and with attr_* and define_method that the
# body calls. A method that the body calls has a default of its own.
def show(label)
  puts "#{label}: #{yield.inspect}"
end

class A
  def self.mk = attr_accessor(:aa)
  def self.dm = define_method(:dm1) { 1 }
  def self.blk = [1].each { attr_reader :bb }
  def self.ce = class_eval { attr_reader :cc }
  def self.ce2 = class_eval { private; attr_reader :cd; define_method(:ce3) { } }
  def self.ev = class_eval("attr_reader :ee; def ef; end; define_method(:eg) { }")
  def inner_def
    def inner = 1
    [1].each { def inner2 = 1 }
    self.class.class_eval { def inner3 = 1 }
    self.class.class_eval { private; def inner4 = 1 }
    eval("def inner5 = 1")
  end
  private
  mk
  dm
  blk
  ce
  ce2
  ev
  attr_reader :own
  [1].each { attr_reader :own_block; def own_def = 1; define_method(:own_dm) { } }
  define_method(:own_m) { 1 }
end
%i[aa aa= dm1 bb cc cd ce3 ee ef eg own own_block own_def own_dm own_m].each do |m|
  show("A##{m}") { [A.public_method_defined?(m), A.private_method_defined?(m)] }
end
A.new.inner_def
%i[inner inner2 inner3 inner4 inner5].each do |m|
  show("A##{m}") { [A.public_method_defined?(m), A.private_method_defined?(m)] }
end

module MF
  module_function
  attr_reader :zz
  attr_accessor :yy
  def ff = 1
  define_method(:gg) { 1 }
end
show("MF") { [MF.singleton_methods.sort, MF.private_instance_methods.sort, MF.instance_methods.sort] }

class B
  method(:private).call
  def b1 = 1
  method(:public).call
  def b2 = 1
  send(:protected)
  def b3 = 1
  method(:private).unbind.bind(self).call
  def b4 = 1
  attr_reader :b5
end
show("B") { [B.public_instance_methods(false), B.protected_instance_methods(false), B.private_instance_methods(false)] }
# zr-test: needs macos linux
