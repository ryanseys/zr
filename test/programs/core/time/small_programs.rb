# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a fixed offset time has an offset but no zone name" do
  # A fixed-offset Time has no zone NAME: CRuby answers nil where the empty
  # string the broken-down form leaves behind came back.
  p Time.utc(2020, 6, 15, 12, 0, 0).getlocal("+05:30").zone
  p Time.utc(2020, 6, 15, 12, 0, 0).getlocal(19800).zone
  p Time.at(0, in: "+09:00").zone
  p Time.new(2020, 1, 1, 0, 0, 0, "+09:00").zone
  p Time.utc(2020, 1, 1).zone
  p Time.utc(2020, 1, 1).utc?
  p Time.at(0, in: "+09:00").utc_offset
  p Time.new(2020, 1, 1, 0, 0, 0, "+09:00").utc_offset
end

part "a hash pattern matches a time through deconstruct keys" do
  t001 = Time.utc(2024, 2, 29, 12, 0, 0)
  p t001.deconstruct_keys([:year])
  case t001
  in { year: 2024 }
    p :matched
  else
    p :no_match
  end
  case t001
  in { year: 1999 } then p :y
  else p :n
  end
  r = (t001 in { year: 2024 }); p r
  r2 = (t001 in { year: 1999 }); p r2
end

part "a negative float epoch floors so the sub second part stays" do
  # A negative epoch floors: second -1 plus a POSITIVE sub-second remainder,
  # never second 0 minus half.

  p Time.at(-0.5).to_i
  p Time.at(-0.5).nsec
  p Time.at(-1).to_i
end

part "a time of a day past the month s end is a day of the next" do
  # Time.new of a day past the end of its month (Feb 30) is a day of the
  # next month (vtm_normalize_month_mday), in its fields as in its epoch
  # second, in UTC and with a fixed offset.
  p Time.new("2026-02-30 00:00:00Z").day
  p Time.new(2026, 2, 30, 0, 0, 0, "Z").month
  p Time.new("2026-02-31 23:00:00 -05:00").to_i
  p Time.new("2026-06-31 12:00:00Z").inspect
end

part "adding a rational moves the sub second part" do
  t = Time.utc(2026, 7, 16, 13, 45, 30)
  p (t + Rational(1, 2)).subsec
  p (t - Rational(1, 2)).subsec
  p (t + Rational(1, 4)).subsec
end

part "asctime and ctime print the same fixed width form" do
  t = Time.utc(2026, 7, 16, 13, 45, 30)
  p t.asctime
  p t.ctime
end

part "asctime to a to r round xmlschema and deconstruct keys" do
  t = Time.at(1_700_000_000.5).utc
  puts t.asctime
  p t.to_a
  p Time.at(100).to_r
  p Time.at(1_700_000_000.7654321).round(3).subsec
  puts t.xmlschema(3)
  p t.deconstruct_keys([:year, :month])
end

part "between and clamp order times" do
  t = Time.utc(2026, 1, 1); a = Time.utc(2000, 1, 1); b = Time.utc(2030, 1, 1)
  p t.between?(a, b)
  p t.clamp(a, b).year
end

part "comparable falls out of and equality and hash go by" do
  # Time includes Comparable, so the whole ordering surface falls out of
  # `<=>`. Equality is by INSTANT, so a Time equals its own UTC copy and they
  # hash alike (which is what makes a Time usable as a Hash key).

  p Time.at(5) < Time.at(6)
  p Time.at(6) > Time.at(5)
  p Time.at(5).between?(Time.at(1), Time.at(9))
  p Time.at(1).clamp(Time.at(2), Time.at(5)).to_i
  p [Time.at(3), Time.at(1), Time.at(2)].sort.map(&:to_i)
  p Time.at(5) == Time.at(5)
  p Time.at(5).getutc == Time.at(5)
  p Time.at(1.5).hash == Time.at(1.5).hash
  p({ Time.at(99) => "found" }[Time.at(99)])
  p (Time.at(5) <=> Time.at(6))
  p (Time.at(5) <=> 5)
end

part "comparing a time with anything else answers nil rather" do
  t = Time.utc(2026, 7, 16, 13, 45, 30)
  p(t == 5); p(t != 5); p(t <=> 5); p(t == "x")
  a = Time.utc(2000,1,1); b = Time.utc(2030,1,1)
  p(a < b); p(a <=> b); p(a == a); p(a <=> "z")
  begin; a < 5; rescue ArgumentError; puts "argerr"; end
end

part "deconstruct keys answers the fields it is asked for" do
  t = Time.utc(2026, 7, 16, 13, 45, 30)
  p t.deconstruct_keys([:year, :month, :day])
  p t.deconstruct_keys([:hour, :min, :sec])
end

part "interpolating a time calls the time s own to s" do
  # A Time interpolates via its own `to_s` -- it is an Object with a runtime
  # table, not a registry class, so `call_user_method` has to find the row.

  t = Time.at(1700000000).getutc
  puts "at #{t}"
  puts "#{t.year}-#{t.month}"
  p t.to_s.class
end

part "interpolation prints a time the way to s does" do
  # Time value in string interpolation calls #to_s
  t = Time.at(0).utc
  puts "at '#{t}'"
  t2 = Time.at(3661).utc
  puts "T=#{t2} end"
  puts "#{Time.at(0).utc}"
end

part "mktime local and utc are the three names of the civil" do
  # Time.mktime / Time.local / Time.utc — all three name the local
  # (and gm/utc) constructor. Time.now and Time.new were already
  # wired; this test covers the aliases plus the UTC variant that
  # uses a timezone-independent days-from-civil epoch.
  t = Time.now
  puts t.class

  t2 = Time.mktime(2025, 1, 15, 10, 30, 0)
  puts t2.year
  puts t2.month
  puts t2.day
  puts t2.hour
  puts t2.min

  t3 = Time.local(2026, 3, 5)
  puts t3.year
  puts t3.month
  puts t3.day

  t4 = Time.utc(2025, 6, 15, 12, 0, 0)
  puts t4.year
  puts t4.month
  puts t4.day
  puts t4.hour
end

part "numeric and time fractional and rounding coercions" do
  # Correctness fixes: Time.utc/local accept a fractional-microsecond 7th
  # argument (Float/Rational) and keep the sub-microsecond nanoseconds;
  # Rational#round honors the `half:` keyword (:up/:even/:down); Float
  # round/truncate with an extreme ndigits stays finite instead of NaN; and
  # Enumerator.new(callable).size invokes the callable lazily. Byte-verified
  # against ruby.

  p Time.utc(2001, 2, 3, 4, 5, 6, 500.5).nsec
  p Time.utc(2020, 1, 1, 0, 0, 0, Rational(1, 2)).nsec
  p Rational(5, 2).round(half: :even)
  p Rational(5, 2).round(half: :down)
  p Rational(5, 2).round(half: :up)
  p Rational(-5, 2).round(half: :even)
  p 1.23.round(400)
  p 1.23.round(-400)
  p 2.5.truncate(1000)
  p Enumerator.new(lambda { 42 }) { |y| y << 1 }.size
  p Enumerator.new(5) { |y| y << 1 }.size
  p Enumerator.new { |y| y << 1 }.size
end

part "regexp introspection linear time and class backrefs" do
  # linear_time? is false only for a real (non-class) backreference. A
  # `\1`/`\k` INSIDE a character class is octal/literal, not a backref, and
  # must compile; a forward backref (`/[\]]\1(a)/`) constructs (never matches).

  p Regexp.linear_time?(/abc/)
  p Regexp.linear_time?(/(a)\1/)
  p Regexp.linear_time?(/[\1]/)
  p Regexp.linear_time?(/[a-z\k<x>]/)
  p Regexp.linear_time?(/[\1](a)\1/)
  p Regexp.linear_time?(/[\]]\1(a)/)
  p(/[\1]/.match?("\x01"))
  p(/[\]]\1(a)/.match("]a").nil?)
end
