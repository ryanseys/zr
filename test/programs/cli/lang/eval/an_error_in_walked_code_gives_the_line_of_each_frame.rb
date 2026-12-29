# The line and the frames of each error, warning and conversion in code
# that the tree-walking interpreter (ZR_EVAL=walk) runs: the ones of
# compiled code.
$stdout.sync = true
$VERBOSE = true
class Warn; def self.w(m) = puts("warn: #{m}"); end
module Warning; def self.warn(m, category: nil) = puts("warn: #{m}"); end
class ToA; def to_a = [caller(1, 1), caller(2, 1)]; end
class ToAry; def to_ary = [caller(1, 1), caller(2, 1)]; end
class ToS; def to_s = "#{caller(1, 1)} #{caller(2, 1)}"; end
class ToHash; def to_hash = { a: caller(1, 1), b: caller(2, 1) }; end
class ToProc; def to_proc = (c = caller(1, 2); proc { c }); end
class Hk; def hash = (puts caller(1, 2).inspect; 1); def eql?(o) = true; end
class Cm; def self.const_missing(n) = [n, caller(1, 2)]; end
class Rc; def self.===(e) = (puts caller(1, 2).inspect; true); end
def t(name, src)
  r = begin
    eval(src, binding, "f.rb", 10)
  rescue Exception => e
    [e.class, e.message.lines.first.chomp, e.backtrace.first(3)]
  end
  puts "#{name}: #{r.inspect}"
end
t "const", "\nNope_a"
t "const at", "\nString::Nope_b"
t "const top", "\n::Nope_c"
t "const scope not module", "\n5::Nope_d"
t "const missing", "\nCm::Foo"
t "const write", "\nFrz = 1; Frz = 2"
t "const write frozen", "\nm = Module.new.freeze\nm::X = 1"
t "const write bad scope", "\n5::X = 1"
t "cvar", "\n@@nope"
t "cvar cls", "class Cvc; self\n@@nope; end"
t "cvar w", "\n@@nope = 1"
t "ivar frozen", "\n1.instance_eval {\n @x = 1 }"
t "gvar ro", "\n$$ = 5"
t "gvar type", "\n$, = 5"
t "gvar type2", "\n$; = 5"
t "gvar type3", "\n$~ = 5"
t "gvar stdout", "\n$stdout = 5"
t "gvar unset", "\n$nope_gvar"
t "splat", "\n[*ToA.new]"
t "splat arg", "\np(\n*ToA.new)"
t "splat bad", "\nclass BadA; def to_a = 5; end\n[*BadA.new]"
t "masgn", "\na, b = ToAry.new; [a, b]"
t "masgn bad", "\nclass BadB; def to_ary = 5; end\na, b = BadB.new"
t "interp", "\n\"\#{ToS.new}\""
t "hash splat", "\n{ **ToHash.new }"
t "hash splat arg", "\ndef hs(**k) = k\nhs(**ToHash.new)"
t "hash splat bad", "\n{ **5 }"
t "block pass", "\n[1].map(&ToProc.new)"
t "block pass bad", "\n[1].map(\n&5)"
t "hash key", "\n{ Hk.new => 1 }.size"
t "yield none", "\nyield 1"
t "yield none def", "def yn\n yield\nend\nyn"
t "range", "\n(1..\"a\")"
t "range2", "\n(Object.new..Object.new)"
t "arity", "def ar(a)\n a\nend\n\nar"
t "arity kw", "def ark(a:)\n a\nend\n\nark"
t "arity kw2", "def ark2(a: 1)\n a\nend\n\nark2(b: 2)"
t "no kw", "def nk(**nil)\n 1\nend\n\nnk(a: 1)"
t "default", "def df(a = \nNope_e)\n a\nend\n\ndf"
t "rescue class", "begin\n raise 'x'\nrescue Rc\n :r\nend"
t "rescue bad", "begin\n raise 'x'\nrescue 5\n :r\nend"
t "case", "case 5\nwhen 1,\n Rc then 1\nend"
t "super none", "\nsuper"
t "super nosuch", "class Sn; def zz\n super\nend; end\nSn.new.zz"
t "alias bad", "class Ab\nalias a b\nend"
t "undef bad", "class Ub\nundef a\nend"
t "undef core", "class Uc\nundef object_id\nend"
t "def core", "class Ud\ndef object_id = 1\nend"
t "def twice", "class Ue\ndef a = 1\ndef a = 2\nend"
t "class mismatch", "class Cma < String; end\nclass Cma < Array; end"
t "class not class", "Cnc = 5\nclass Cnc; end"
t "class sup", "\nclass Cns < 5; end"
t "module not module", "Mnm = 5\nmodule Mnm; end"
t "sclass", "\nclass << 5; end"
t "def singleton", "\ndef (5).x = 1"
t "def frozen", "class Dff; freeze\ndef x = 1; end"
t "op assign", "x = nil\nx.foo += 1"
t "op assign2", "x = [1]\nx[0] += nil"
t "op assign3", "x = Object.new\nx[0] ||= 1"
t "regexp", "x = '('\n/\#{x}/"
t "flipflop", "(1..5).select { |i| true if (i == 2)..(i == 4) }"
t "nested raise", "[1].each do |x|\n [2].each { |y|\n raise 'deep' }\nend"
t "method_missing", "\nnope_x"
t "method_missing2", "\nself.nope_y(1)"
t "method_missing3", "\nnil.foo"
t "private", "\n5.puts 1"
t "retry", "n = 0\nbegin\n n += 1\n raise 'x' if n < 3\n n\nrescue\n retry\nend"
t "local typo", "foobar = 1\nfoobaz"
t "ensure", "begin\n raise 'a'\nensure\n Nope_f\nend"
t "defined", "[defined?(Nope_g), defined?(@@z), defined?(super), defined?(yield), defined?(Cm::Foo), defined?(String.new.foo)]"
t "alias gvar", "alias $new_g $old_g\n$new_g = 1\n$old_g"
t "BEGIN", "BEGIN { puts 'b' }\n1"
t "str freeze", "'lit' << 'x'"
t "redo", "c = 0\n[1].each { |x| c += 1; redo if c < 3 }\nc"
begin
  eval("def did_a; fooo_bar = 1\n foo_bar; end\ndid_a", binding, "f.rb", 3)
rescue NameError => e
  puts e.detailed_message(highlight: false), e.backtrace.first(2)
end
# zr-test: env ZR_EVAL=walk
# zr-test: needs macos linux
# zr-test: limits build_mb=6144 run_mb=3072
