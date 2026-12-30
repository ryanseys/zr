# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "redo keeps the block parameters" do
  # `redo` re-runs the block BODY; it does not re-yield, so the block's
  # parameters and block-locals keep the values the body gave them.
  n = 0
  [1].each do |x; y|
    y ||= 0
    x += 10
    y += 100
    n += 1
    redo if n < 2
    p [x, y]
  end

  # The same rule when the redo crosses an `ensure`.
  m = 0
  [1].each do |v|
    v += 1
    begin
      m += 1
      redo if m < 3
    ensure
      nil
    end
    p v
  end

  # A `while` loop's `redo` re-runs the body without re-testing.
  i = 0
  k = 0
  while i < 1
    k += 1
    i += 1 if k >= 2
    redo if k < 2
  end
  p [i, k]
end

part "return nil call scalar return" do
  # A method whose return type is a concrete scalar (here Integer, pinned by the
  # `42` branch) but one branch's value is a call that resolves to nil through a
  # nil/unresolved receiver. The method must still compile. The nil branch never
  # runs here.
  module AR
    def self.adapter
      nil
    end
  end

  class Base
    def self.count(flag)
      if flag
        42
      else
        AR.adapter.count("x")   # nil receiver -> nil into the Integer return
      end
    end
  end

  puts Base.count(true).to_s
end

part "return unify isa early return" do
  # The same shape on an instance method. The method early-returns
  # the param when `value.is_a?(Hash)` is false, and else falls
  # through to a String. The early `return value` gives the Integer
  # as it is.

  class Host
    def stringify_keys(value)
      return value unless value.is_a?(Hash)
      "stringified"
    end
  end

  # The early-return path returns the int parameter as-is.
  puts Host.new.stringify_keys(42)

  # The fall-through path returns the pointer-shaped value.
  puts Host.new.stringify_keys({"a" => 1})
end

part "until and an unless guard never send a programs bang" do
  # `until` and an `unless` guard test truthiness as a branch does, so a
  # class that defines `!` cannot turn them. `x&.!` is a safe call of `!`.
  class Always
    def ! = true
  end

  n = 0
  until Always.new
    n += 1
    break
  end
  p n

  k = 0
  k += 1 until k >= 3 || Always.new
  p k

  r = case 1
      in Integer unless Always.new then :guarded
      else :else
      end
  p r

  p nil&.!
  p Always.new&.!
  p(!Always.new)
end

part "valued break proc" do
  # break inside a lambda returns from the LAMBDA (CRuby); break inside an
  # explicitly created non-lambda proc raises LocalJumpError "break from
  # proc-closure" when called -- even while the creating iterator is live.
  l = -> { break 9 }
  p l.call
  p lambda { break }.call

  # lambda break runs intervening ensures on its way out
  l2 = -> { begin; break 3; ensure; puts "le"; end }
  p l2.call

  # a lambda created and broken inside an iterator stays lambda-local
  p([1].map { l3 = -> { break 42 }; l3.call })

  # an escaped proc raises when called after its context is gone
  def orphan; proc { break 1 }; end
  begin
    orphan.call
  rescue LocalJumpError => e
    puts "#{e.class}: #{e.message}"
  end

  # ...and CRuby raises for an explicit proc even while the iterator is live
  [1, 2].each do |x|
    pr = proc { break :pb }
    begin
      pr.call
    rescue LocalJumpError => e
      puts "live: #{e.message}"
    end
  end
  puts "done"
end

part "while break value" do
  # A valued break from a while used in value position yields that value.
  def s(x); x; end
  n = s(0)
  r = while true
    n += 1
    break "stopped at #{n}" if n == 3
  end
  p r
  m = s(0)
  r2 = while true
    m += 1
    break m * 10 if m == 5
  end
  p r2
end

part "while tail return type" do
  def find(x)
    while true
      return "hit" if x > 0
      return "" if x < -10
      x += 1
    end
  end
  v = find(5)
  puts v.upcase
  def count_up(x)
    until false
      return x * 2 if x > 3
      x += 1
    end
  end
  puts count_up(1) + 10
  def with_break(x)
    while true
      break if x > 0
    end
  end
  puts with_break(1).inspect
  def finite(x)
    while x < 3
      return "s" if x == 2
      x += 1
    end
  end
  puts finite(0).inspect
  puts finite(1).inspect
end
