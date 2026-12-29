# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a sub second argument past its unit s range carries into" do
  p Time.at(1, 1_000_000).to_i
  p Time.at(1, 1_000_000).usec
  p Time.at(1, 1_500_000).to_i
  p Time.at(1, 1_500_000).usec
  p Time.at(0, 2500, :millisecond).to_f
  p Time.at(1, 500).usec
end

part "asctime to a to r round floor ceil and deconstruct keys" do
  # Time#asctime/to_a/to_r/round/floor/ceil/xmlschema/deconstruct_keys.
  # All in UTC so the golden output is portable across build hosts.
  t = Time.at(1_700_000_000.5).utc
  puts t.asctime
  p t.to_a
  p t.to_r
  p Time.at(100).to_r                 # always Rational, even whole: (100/1)
  p t.round.subsec                    # 0
  p Time.at(1_700_000_000.7654321).round(3).subsec
  p Time.at(1_700_000_000.7654321).floor(2).subsec
  p Time.at(1_700_000_000.7654321).ceil(2).subsec
  p Time.at(-0.5).round.to_r          # half-up toward +Infinity => (0/1)
  puts t.xmlschema
  puts t.xmlschema(3)
  p t.deconstruct_keys([:year, :month, :day])
  p t.deconstruct_keys(nil)
end

part "gmtime and localtime flip the presentation flag leaving" do
  # Time#gmtime / #localtime (and the getutc / getlocal variants) flip the
  # UTC-presentation flag. The underlying instant is unchanged, so these
  # checks stay timezone-independent.
  t = Time.utc(2000, 1, 2, 3, 4, 5)

  # gmtime / getutc present the instant in UTC.
  p t.gmtime.year
  p t.gmtime.hour
  p t.getutc.hour
  p t.getutc.min

  # localtime changes the presentation, but flipping back to UTC restores
  # the original broken-down fields (the instant is preserved).
  p t.localtime.utc.hour
  p t.localtime.getutc.year

  # The epoch second is invariant across presentation flips.
  p t.to_i == t.localtime.to_i
  p t.to_i == t.gmtime.to_i
end

part "time time is a typeerror and between with a non time bound" do
  # Time + Time is a TypeError. Time#between? and Time#clamp with non-Time
  # bounds give an ArgumentError.
  t = Time.utc(2020, 1, 2)
  u = Time.utc(2020, 1, 3)
  begin; p(t + t); rescue => e; p e.class; end
  begin; p t.between?(1, 2); rescue => e; p e.class; end
  begin; p t.clamp(1, 2); rescue => e; p e.class; end
  p((t + 60).to_i - t.to_i)
  p t.between?(Time.utc(2020, 1, 1), u)
  p((u - t).to_i)
end

part "to a answers the civil parts with the zone and to r the" do
  t = Time.utc(2026, 7, 16, 13, 45, 30)
  p t.to_a
  p t.to_r
end

part "tv sec and to r answer on a time read out of an array or a" do
  a001 = [Time.utc(2020, 1, 2)]
  p a001[0].tv_sec
  p a001[0].to_r
  h003 = { k: Time.utc(2020, 1, 2) }
  p h003[:k].tv_sec
  t = Time.utc(2020, 1, 2)
  p t.tv_sec
  p t.to_r
  p a001[0].to_i
  p a001[0].year
end

part "utc usec nsec and tv sec read the fields the instant" do
  # Time instance accessors that read existing sp_Time fields:
  #   utc? / gmt?      -> the is_utc presentation flag (bool)
  #   tv_usec / usec   -> microsecond fraction (tv_nsec / 1000)
  #   tv_nsec / nsec   -> nanosecond fraction
  #   tv_sec           -> whole epoch seconds (alias of to_i)
  g = Time.utc(1997, 11, 21, 9, 55, 6)
  puts g.utc?
  puts g.gmt?

  l = Time.local(1997, 11, 21, 9, 55, 6)
  puts l.utc?

  a = Time.at(1.5)
  puts a.tv_sec
  puts a.tv_usec
  puts a.usec
  puts a.tv_nsec
  puts a.nsec
  puts a.utc?
end
