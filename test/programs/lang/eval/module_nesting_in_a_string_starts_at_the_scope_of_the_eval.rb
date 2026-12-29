# Module.nesting and the constants in the string of each form of eval: the
# scope that the form opens is first, then the scopes of the call. A form
# that a Method calls has no caller with a scope of its own.
C = Class.new
p C.class_eval("Module.nesting")
p C.instance_eval("Module.nesting")
p C.send(:class_eval, "Module.nesting")
p C.public_send(:class_eval, "Module.nesting")
class D
  p C.class_eval("Module.nesting")
  p eval("Module.nesting")
  p method(:eval).call("Module.nesting")
  class E
    p Module.nesting
    p Module.method(:nesting).call
    p [1].map { Module.nesting }
    p eval("Module.nesting")
    p C.class_eval("Module.nesting")
    p C.class_eval("eval('Module.nesting')")
    p C.class_eval("class F; Module.nesting; end")
    p C.class_eval("[1].map { Module.nesting }")
    p C.class_eval { Module.nesting }
    p C.instance_eval { Module.nesting }
    p C.instance_eval("class F; Module.nesting; end")
    p binding.eval("Module.nesting")
    B = binding
    p Module.constants.include?(:B)
    p eval("Module.constants.include?(:B)")
    p C.class_eval("[Module.constants.include?(:B), Module.constants.include?(:F)]")
    p C.class_eval { [Module.constants.include?(:B), Module.constants.include?(:F)] }
  end
end
p D::E::B.eval("Module.nesting")
p eval("Module.nesting", D::E::B)
p TOPLEVEL_BINDING.eval("Module.nesting")
module N
  class C
    def self.a = eval("Module.nesting")
    def self.b = class_eval("Module.nesting")
    def self.c = instance_eval("Module.nesting")
    def self.d = String.class_eval("Module.nesting")
    def self.e = binding.eval("Module.nesting")
    def self.f = eval("Module.nesting", TOPLEVEL_BINDING)
    def self.g = eval("eval('Module.nesting')")
    def self.h = String.class_eval("class Zed; NN = Module.nesting; end; Zed::NN")
    def self.i = eval("[1].map { Module.nesting }")
    def self.j = String.class_eval { Module.nesting }
  end
end
%i[a b c d e f g h i j].each { |name| p [name, N::C.send(name)] }
# zr-test: needs macos linux
