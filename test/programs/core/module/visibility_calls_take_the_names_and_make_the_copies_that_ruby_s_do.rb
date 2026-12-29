# `private`, `public`, `module_function` and their kin: the names that they
# take, the copies that they make, the hooks and the warnings.
$log = []
def t(l)
  $log.clear
  r = begin
    yield
  rescue Exception => e
    "#{e.class}: #{e.message.sub(/0x\h+/, "")}"
  end
  puts "#{l}: #{r.inspect} #{$log.inspect}"
end
def nm(*sup, &b)
  Module.new do
    sup.each { |s| include s }
    def self.method_added(n) = $log << [:added, n]
    def self.singleton_method_added(n) = $log << [:sadded, n]
    module_eval(&b) if b
  end
end
t("array") { m = nm { def a = 1; def b = 2 }; $log.clear; r = (m.module_eval { module_function [:a, :b] } rescue $!.message); [r, m.private_instance_methods(false).sort, m.singleton_methods.sort] }
t("array of one") { m = nm { def a = 1; def b = 2 }; $log.clear; r = (m.module_eval { module_function [:a] } rescue $!.message); [r, m.private_instance_methods(false).sort, m.singleton_methods.sort] }
t("array and name") { m = nm { def a = 1; def b = 2 }; $log.clear; r = (m.module_eval { module_function [:a], :b } rescue $!.message); [r, m.private_instance_methods(false).sort, m.singleton_methods.sort] }
t("names") { m = nm { def a = 1; def b = 2 }; $log.clear; r = (m.module_eval { module_function :a, :b } rescue $!.message); [r, m.private_instance_methods(false).sort, m.singleton_methods.sort] }
t("name and missing") { m = nm { def a = 1; def b = 2 }; $log.clear; r = (m.module_eval { module_function :a, :zz, :b } rescue $!.message[/undefined .*for module/]); [r, m.private_instance_methods(false).sort, m.singleton_methods.sort] }
t("inherited") { s = nm { def a = 1 }; m = nm(s); $log.clear; r = m.module_eval { module_function :a }; [r, m.private_instance_methods(false).sort, m.singleton_methods.sort, m.a, m.instance_method(:a).owner == m] }
t("inherited private") { s = nm { private def a = 1 }; m = nm(s); $log.clear; r = m.module_eval { module_function :a }; [r, m.private_instance_methods(false).sort, m.singleton_methods.sort, m.a] }
t("inherited copy") { s = nm { def a = 1 }; m = nm(s); m.module_eval { private :a }; $log.clear; r = m.module_eval { module_function :a }; [r, m.private_instance_methods(false).sort, m.singleton_methods.sort, m.a] }
t("object") { m = nm; $log.clear; r = m.module_eval { module_function :inspect }; [r, m.private_instance_methods(false).sort, m.singleton_methods.sort] }
t("private array") { m = nm { def a = 1; def b = 2 }; $log.clear; r = (m.module_eval { private [:a, :b] } rescue $!.message); [r, m.private_instance_methods(false).sort] }
t("private array and name") { m = nm { def a = 1; def b = 2 }; $log.clear; r = (m.module_eval { private [:a], :b } rescue $!.message); [r, m.private_instance_methods(false).sort] }
t("private name and array") { m = nm { def a = 1; def b = 2 }; $log.clear; r = (m.module_eval { private :b, [:a] } rescue $!.message); [r, m.private_instance_methods(false).sort] }
t("private nested array") { m = nm { def a = 1; def b = 2 }; $log.clear; r = (m.module_eval { private [[:a, :b]] } rescue $!.message); [r, m.private_instance_methods(false).sort] }
t("private empty array") { m = nm { def a = 1; def b = 2 }; $log.clear; r = (m.module_eval { private []; def c = 3 } rescue $!.message); [r, m.private_instance_methods(false).sort] }
t("private to_ary") { o = Object.new; def o.to_ary = [:a, :b]; m = nm { def a = 1; def b = 2 }; $log.clear; r = (m.module_eval { private o }.equal?(o) rescue $!.message.sub(/0x\h+/, "")); [r, m.private_instance_methods(false).sort] }
t("private_class_method array") { c = Class.new { def self.a = 1; def self.b = 2 }; r = c.private_class_method([:a, :b]).equal?(c); [r, c.singleton_methods.sort] }
t("private_class_method array and name") { c = Class.new { def self.a = 1; def self.b = 2 }; r = (c.private_class_method([:a], :b).equal?(c) rescue $!.message); [r, c.singleton_methods.sort] }
t("private frozen none") { c = Class.new.freeze; c.class_eval { private } }
t("private frozen empty") { c = Class.new.freeze; c.send(:private, []) }
t("public returns") { c = Class.new { def a = 1; def b = 2; $r = [public(:a), public(:a, :b), public([:a]), public([]), private] }; $r }
Warning[:performance] = true
def Warning.warn(m, category: nil) = $log << [m[/warning: .*/], category]
t("private operator") { Integer.send(:private, :succ); (1.succ rescue $!.class) }
t("public operator") { Integer.send(:public, :succ); 1.succ }
t("inherited operator") { c = Class.new(String); c.send(:private, :+); (c.new("a") + "b" rescue $!.class) }
$VERBOSE = true
t("redefined twice") { m = nm { def a = 1; def b = 2; def self.a = 5; def self.b = 6 }; $log.clear; m.module_eval { module_function :a, :b }; [m.a, m.b] }
$VERBOSE = false
module MFI; module_function :inspect; end
t("named object") { [MFI.inspect, MFI.singleton_methods, MFI.private_instance_methods(false)] }
module MFN; module Inner; end; include Inner; module_function :inspect; end
t("named object over a module") { [MFN.inspect.sub(/0x\h+/, ""), MFN.singleton_methods, MFN.private_instance_methods(false)] }
module MFP; module_function :puts; end
t("private of object") { [MFP.singleton_methods, MFP.private_instance_methods(false), MFP.respond_to?(:puts)] }
module MFO; def self.inspect = "own"; module_function :inspect; end
t("own singleton") { MFO.inspect }
t("super") { s = Module.new { def a = [:s, defined?(super)] }; m = Module.new { include s; module_function :a }; m.a }
t("copied twice") { m = nm { def a = 1 }; m.module_eval { module_function :a; module_function :a }; [m.a, m.singleton_methods.sort] }
class PO; def m = 1; end
class PA < PO; private :m; end
class PB < PA; public :m; end
t("copy of a copy") { [PB.new.m, (PA.new.m rescue $!.message), PB.instance_method(:m).owner, PB.new.method(:m).unbind.inspect] }
t("prepended") { c = Class.new { def m = 1; prepend Module.new { def m = [2, super] }; private :m }; [(c.new.m rescue $!.message.sub(/0x\h+/, "")), c.new.send(:m)] }
t("refinement") { m = Module.new { refine(PO) { private :m } }; :ok }
t("changing names") { a = [:a, nil, :b]; o = Object.new; o.define_singleton_method(:to_str) { a.replace([:a]); "b" }; a[1] = o; m = nm { def a = 1; def b = 2 }; m.module_eval { private a }; m.private_instance_methods(false) }
t("bad to_ary") { o = Object.new; def o.to_ary = 5; Class.new { private o } }
# Warning.warn can move the table of the methods between the two changes
# that a module_function makes.
$VERBOSE = true
module Moved
  def a = 1
  def self.a = 2
end
def Warning.warn(m, category: nil)
  puts m[/warning: .*/]
  $told ||= 300.times { |i| Moved.define_method("m#{i}") { i } }
end
module Moved
  module_function :a
end
p Moved.a, Moved.private_instance_methods(false), Moved.instance_methods(false).size
