# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a repeated symbol writes a link and a float writes cruby s" do
  # Marshal writer: a repeated symbol emits a `;<index>` link (CRuby writes each
  # symbol in full once), and floats use CRuby's Marshal text -- the shortest
  # round-tripping %g with the exponent normalized (0.0 -> "0", 100.0 -> "1e2",
  # 1e-9 -> "1e-9") -- not Ruby's to_s. Compared as raw bytes.
  d = Marshal.dump([:ab, :cd, :ab])
  puts d.bytes.join(",")
  puts Marshal.dump(100.0).bytes.join(",")
  p Marshal.load(Marshal.dump([:a, :a]))
  p Marshal.load(Marshal.dump([100.0, 1e-9, 0.0]))
  h = Marshal.load(Marshal.dump({a: 1, b: 2}))
  p h[:a] + h[:b]
end

part "a wide fixnum takes an index and is never linked" do
  # Marshal.dump writes an Integer past 31 bits that is still a Fixnum as
  # a new Bignum record each time: it takes an object index, so later links
  # count it, but no record links back to it. A real Bignum object is
  # linked when it comes again.
  s = +"shared"
  p Marshal.dump([2**40, s, 2**41, s, 2**40])
  x = 2**40
  p Marshal.dump([x, x, s, s])
  p Marshal.dump([2**62 - 1, -2**62, 2**30, -2**30 - 1, 2**30 - 1])
  big = 2**70
  p Marshal.dump([big, s, big, s])
  p Marshal.dump([2**62, 2**62])
  p Marshal.dump({ 2**40 => s, s => 2**40 })
  loaded = Marshal.load(Marshal.dump([2**40, s, 2**41, s, 2**40, big, big]))
  p loaded, loaded[1].equal?(loaded[3]), loaded[5].equal?(loaded[6])
  p Marshal.load(Marshal.dump(2**40..2**41)), Marshal.load(Marshal.dump([-2**62, s, s]))
end

part "load links a loaded object after its ivars" do
  # Marshal.load: what `_load` builds takes its link index after the
  # ivars of its payload, so a Time with a zone name dumped twice loads
  # as one object, and a Regexp with ivars links as before.
  t = Time.now
  a, b = Marshal.load(Marshal.dump([t, t]))
  p a.equal?(b), a == t
  r = /ab/
  x, y = Marshal.load(Marshal.dump([r, r, "ü"]))
  p x.equal?(y), x
end
