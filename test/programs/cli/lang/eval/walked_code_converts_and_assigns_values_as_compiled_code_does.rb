# Conversions, assignments and conditions of code that the tree-walking
# interpreter (ZR_EVAL=walk) runs, on values that have few methods or
# odd ones.
$VERBOSE = nil
def show(name)
  v = begin
    yield
  rescue Exception => e
    [e.class, e.message.gsub(/0x\h+/, "0x")]
  end
  puts "#{name}: #{v.inspect}"
end
def ev(s) = eval(s)
ev(<<~R)
  class Prox < BasicObject
    def initialize(t) = @t = t
    def method_missing(n, *a, &b) = @t.__send__(n, *a, &b)
    def respond_to_missing?(*) = true
    def raw = @t
    def has = defined?(@t)
    def hasnt = defined?(@zz)
    def lazy = @lazy ||= [1]
    def bump = (@n ||= 0; @n += 1)
    def cond(x) = x ? :yes : :no
  end
R
show("proxy") { x = Prox.new([3, 1]); [x.sort, x.raw, x.has, x.hasnt, x.lazy, x.bump, x.bump] }
show("proxy cond") { ev("x = Prox.new(nil); x ? 1 : 2") }
show("proxy and") { ev("x = Prox.new(nil); (x && 1)") }
show("proxy not") { ev("b = BasicObject.new; !b") }
show("proxy or=") { ev("b = BasicObject.new; c = b; c ||= 1; c.__id__ == b.__id__") }
show("safe nav") { ev("class NilLike; def nil? = true; def x = 5; end; NilLike.new&.x") }
show("nil like cond") { ev("NilLike.new ? 1 : 2") }
show("== like cond") { ev("class EqAll; def ==(o) = true; def !=(o) = false; end; EqAll.new ? 1 : 2") }
show("splat basic") { ev("b = BasicObject.new; [*b].size") }
show("masgn hash") { ev("a, b = { x: 1 }; [a, b]") }
show("masgn struct") { ev("S = Struct.new(:x, :y); a, b = S.new(1, 2); [a, b]") }
show("masgn to_ary") { ev("class TA; def to_ary = [1, 2]; end; a, b = TA.new; [a, b]") }
show("masgn to_ary nil") { ev("class TB; def to_ary = nil; end; a, b = TB.new; [a.class, b]") }
show("masgn to_ary bad") { ev("class TC; def to_ary = 5; end; a, b = TC.new; [a.class, b]") }
show("masgn nested hash") { ev("(a, b), c = { x: 1 }, 2; [a, b, c]") }
show("masgn basic") { ev("b = BasicObject.new; x, y = b; [x.__id__ == b.__id__, y]") }
show("block hash destructure") { ev("[[{ a: 1 }, 2]].each { |(h, x), y| $r = [h, x, y] }; $r") }
show("block each_with_index hash") { ev("[{ a: 1 }].each_with_index.map { |(h), i| [h, i] }") }
show("block to_ary") { ev("[TA.new].map { |a, b| [a, b] }") }
show("proc to_ary one") { ev("proc { |a| a.class }.call(TA.new)") }
show("proc to_ary two") { ev("proc { |a, b| [a, b] }.call(TA.new)") }
show("proc to_ary rest") { ev("proc { |a, *b| [a, b] }.call(TA.new)") }
show("proc to_ary only rest") { ev("proc { |*b| b.size }.call(TA.new)") }
show("splat to_a") { ev("class TD; def to_a = [7, 8]; end; [*TD.new, 9]") }
show("splat to_a nil") { ev("class TE; def to_a = nil; end; [*TE.new].size") }
show("splat to_a bad") { ev("class TF; def to_a = 5; end; [*TF.new].size") }
show("splat to_a private") { ev("class TG; private def to_a = [1, 2]; end; [*TG.new].size") }
show("splat range") { ev("[*1..3, *nil, *'a']") }
show("args splat") { ev("def va(*a) = a; va(*TD.new, *{ a: 1 })") }
show("dsplat nil") { ev("{ **nil, a: 1 }") }
show("dsplat bad") { ev("{ **5 }") }
show("dsplat to_hash") { ev("class TH; def to_hash = { q: 1 }; end; { **TH.new }") }
show("dsplat kwargs") { ev("def kw(**k) = k; kw(**TH.new, r: 2)") }
show("interp enc") { ev("s = \"\\xff\".b; [\"\#{s}\".encoding, \"\#{s}a\".encoding, \"é\#{:a}\".encoding]") }
show("interp clash") { ev("s = \"\\xff\".b; \"é\#{s}\"") }
show("interp to_s bad") { ev("class TI; def to_s = 5; end; \"\#{TI.new}\"") }
show("interp basic") { ev("\"\#{BasicObject.new}\"") }
show("interp nil") { ev("\"a\#{nil}b\#{1}\"") }
show("interp usascii") { ev("\"\#{1}\".encoding") }
show("ivar on frozen") { ev("'a'.freeze.instance_eval { @a = 1 }") }
show("ivar masgn") { ev("Object.new.instance_eval { @a, @b = 1, 2; [@a, @b, defined?(@a), defined?(@c)] }") }
show("ivar int") { ev("5.instance_eval { @a }") }
show("ivar set int") { ev("5.instance_eval { @a = 1 }") }
show("basic iv") { ev("BasicObject.new.instance_eval { @a = 3; @a }") }
show("basic masgn") { ev("BasicObject.new.instance_eval { @a, b = 3, 4; [@a, b] }") }
show("kw errors") { ev("def ke(a:, b:, c: 1) = 1; ke(c: 1)") }
show("kw unknown") { ev("ke(a: 1, b: 2, x: 1, y: 1)") }
show("kw unknown str") { ev("ke(a: 1, b: 2, 'x' => 1)") }
show("kw arity") { ev("ke(1)") }
show("kw nil") { ev("def kn(a, **nil) = a; kn(1, b: 2)") }
show("kw nil hash") { ev("kn({ b: 2 })") }
show("no block") { ev("def nb(&nil) = 1; nb { }") }
show("op assign safe") { ev("n = nil; n&.foo += 1") }
show("index op assign") { ev("h = Hash.new(0); h[:a] += 1; h[:b] ||= 5; h[:b] &&= 6; h") }
show("case basic") { ev("case 5 when BasicObject.new then 1 else 2 end") }
show("while basic") { ev("b = BasicObject.new; i = 0; i += 1 while b && i < 3; i") }
show("return splat") { ev("def rs = (return *nil); rs") }
show("hash literal str key") { ev("k = +'a'; h = { k => 1 }; k << 'b'; [h, h.keys.first.frozen?]") }
show("nested default") { ev("def nd(a, b = a * 2, *c, d, e: b + d, **f) = [a, b, c, d, e, f]; [nd(1, 2), nd(1, 2, 3), nd(1, 2, 3, 4, e: 0, g: 1)]") }
# zr-test: env ZR_EVAL=walk
# zr-test: needs macos linux
# zr-test: limits build_mb=6144 run_mb=3072
