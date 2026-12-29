# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "array frozen slice bang" do
  # Array#slice! must raise FrozenError on a frozen array, like the other
  # mutators.
  a = [1, 2, 3]
  a.freeze
  begin
    a.slice!(0, 1)
    puts "BUG: no raise"
  rescue FrozenError
    puts "int slice!"
  end

  s = ["a", "b", "c"]
  s.freeze
  begin
    s.slice!(1, 1)
    puts "BUG: no raise"
  rescue FrozenError
    puts "str slice!"
  end
end

part "frozen string double shovel" do
  s001 = +"x"; s001.freeze
  p(begin; s001 << "y"; rescue FrozenError => e001; e001.receiver; end)
  p(begin; s001 << "y"; rescue FrozenError => e002; e002.receiver; end)
  s2 = +"a"; s2 << "b"; p s2
  s3 = "c".dup; s3.freeze; r3 = (begin; s3 << "d"; rescue FrozenError; :fz; end); p r3
  p s3.frozen?
end

part "interns by content so two dedups of equal contents answer" do
  # String#-@ / #dedup interns by content: two dedups of equal contents return
  # the same immortal frozen object.
  p("hello".dedup.equal?("hello".dedup))
  p((-"world").equal?(-"world"))
  p(("he" + "llo").dedup.equal?("hello".dedup))   # computed string interns too
  p("".dedup.equal?("".dedup))
  p((-"a").equal?(-"b"))                            # different contents differ
  p("frozen".dedup.frozen?)
  p(-"frozen")
end

part "is one shared string" do
  # `"lit".freeze` at any site answers the one frozen String the fstring
  # table holds for those bytes, as -"lit" and String#dedup do: the core
  # rows ruby defines on String itself leave the literal fast path alone.
  p "lit".freeze.equal?("lit".freeze), (-"lit").equal?(-"lit"), (-"lit").equal?("lit".freeze), "x".dedup.equal?("x".freeze)
  p nil === nil, [1].freeze.frozen?, "a".freeze.frozen?
end

part "on a string already frozen answers the receiver itself" do
  # String#-@ on an already-frozen string returns the receiver itself.
  a = "abc".freeze
  p((-a).equal?(a))
  c = -"xyz"
  p((-c).equal?(c))
end

part "to f reads underscores clear answers a value byteslice" do
  # String conformance: to_f underscores, -@ frozen, clear as a value,
  # byteslice OOB->nil / boundary / Range, === with a non-String arg.
  p "1_000.5".to_f
  p "3.14".to_f
  p "abc".to_f
  p "x".-@.frozen?
  s = "abc"; v = s.clear; p v; p s
  p "abc".byteslice(5)
  p "abc".byteslice(3)
  p "abc".byteslice(2)
  p "abc".byteslice(3, 0)
  p "hello".byteslice(1..3)
  p "hello".byteslice(2..)
  p "hello".byteslice(10..12)
  p("abc" === nil)
  p("abc" === "abc")
  p("abc" === "xyz")
end
