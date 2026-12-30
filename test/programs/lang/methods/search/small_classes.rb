# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "anonymous rest and keyword rest are values" do
  # A bare `*` or `**` stands for the anonymous rest parameters wherever
  # a splat can: in an array literal and as an index.
  def m(*) = [*]
  p m(1, 2), m

  def n(*) = (h = {k: 1}; h[*] += 1; h)
  p n(:k)

  def o(**) = [**]
  p o, o(a: 1)

  def mixed(*, **) = [0, *, **]
  p mixed(1, b: 2), mixed
end

part "codegen const lookup in toplevel method" do
  # A top-level method body reads a top-level CONSTANT.

  FOO = 42
  def show; puts FOO; end
  show
end

part "find ifnone" do
  # find/detect with an ifnone proc: called only when no element matches;
  # a match (including a nil element) ignores it. The result carries whatever
  # the proc returns.
  def f_int(a) = a.find(-> { -1 }) { |x| x > 10 }
  p f_int([1, 2, 3])
  p f_int([1, 20, 3])

  def f_str(a) = a.detect(-> { "none" }) { |s| s.start_with?("z") }
  p f_str(["ab", "cd"])
  p f_str(["ab", "zx"])

  def f_poly(a) = a.find(-> { :missing }) { |x| x == 42 }
  p f_poly([1, "two", :three])
  p f_poly([1, 42, "three"])

  def f_nil_ret(a) = a.find(-> { nil }) { |x| x > 99 }
  p f_nil_ret([1, 2])

  def f_nil_elem(a) = a.find(-> { :fallback }) { |x| x.nil? }
  p f_nil_elem([1, nil, 3])

  ifnone_ran = 0
  counter = -> { ifnone_ran += 1; :ran }
  p [5, 6].find(counter) { |x| x > 5 }
  p ifnone_ran
  p [5, 6].find(counter) { |x| x > 9 }
  p ifnone_ran

  def f_raise(a)
    a.find(-> { raise ArgumentError, "empty search" }) { |x| x > 9 }
  rescue => e
    "#{e.class}: #{e.message}"
  end
  p f_raise([1, 2])
end

part "target multi assign lhs into indexed slots" do
  # Indexed-slot compound writes — `a[i] OP= v`, `a[i] &&= v`,
  # `a[i] ||= v`, `a[i], b[j] = ...`. Was four tests; merged here.
  # The op_assign section's `class Vec` is unique; locals reused
  # across the originals (`xs`, `counts`, etc.) get per-section
  # prefixes so the merged script's type inference doesn't unify
  # them or carry hash content across sections.

  class Vec
    attr_accessor :data
    def initialize(n)
      @data = Array.new(n, 0.5)
    end
  end


  # `a[0], b[1] = 1, 2` -- each LHS slot is an IndexTargetNode.
  xs_t = [10, 20, 30]
  ys_t = [100, 200, 300]
  xs_t[0], ys_t[2] = 1, 999
  puts xs_t[0]                 # 1
  puts xs_t[1]                 # 20
  puts ys_t[2]                 # 999

  # Same-array two-slot swap.
  zs_t = [1, 2, 3, 4, 5]
  zs_t[0], zs_t[4] = zs_t[4], zs_t[0]
  puts zs_t[0]                 # 5
  puts zs_t[4]                 # 1

  # Hash slot mixed with array slot in one multi-assign.
  counts_t = {"a" => 0, "b" => 0}
  arr_t = [0, 0, 0]
  counts_t["a"], arr_t[1] = 42, 99
  puts counts_t["a"]           # 42
  puts arr_t[1]                # 99
end

part "values at splat" do
  # values_at with a splatted array expands each element as a separate
  # key/index.
  a = [10, 20, 30, 40, 50]
  idx = [1, 3]
  p a.values_at(*idx)
  p a.values_at(0, *idx, 4)
  p a.values_at(*[])

  h = { "a" => 1, "b" => 2, "c" => 3 }
  keys = ["a", "c"]
  p h.values_at(*keys)
  p h.values_at("a", *["b", "c"])
  p h.values_at(*["x", "a"])

  sh = { one: 10, two: 20 }
  p sh.values_at(*[:two, :one])

  pa = [1, "two", :three, 4.0]
  p pa.values_at(*[1, 3])
end
