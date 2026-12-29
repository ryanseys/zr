# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "regexp linear time value" do
  p(Regexp.linear_time?(/(a)\1/))
  a001 = /(a)\1/; p(Regexp.linear_time?(a001))
  p(Regexp.linear_time?("(a)\\1"))
  p(Regexp.linear_time?(/abc/))
  b1 = /abc/; p(Regexp.linear_time?(b1))
  p(Regexp.linear_time?("abc"))
end

part "reports its dst flag" do
  # `Time#isdst`/`#dst?` report the broken-down time's DST flag; a UTC time is
  # never in DST.

  t = Time.at(0).utc
  p t.isdst
  p t.dst?
end

part "respond to knows time s own readers and no others" do
  t = Time.utc(2026, 7, 16, 13, 45, 30)
  p t.respond_to?(:no_such_method)
  p t.respond_to?(:succ)
  p t.respond_to?(:year)
end

part "round floor and ceil with no argument answer whole" do
  p Time.at(1.5).round.to_i
  p Time.at(1.9).floor.to_i
  p Time.at(1.1).ceil.to_i
  p Time.at(1.4).round.to_i
end

part "the argument s type picks plus a number is a time minus a" do
  # `t + n` answers a Time; `t - other_time` answers a Float of seconds; `t -
  # n` answers a Time. The argument's type picks.

  t = Time.at(1700000000).getutc
  p (t + 60).to_i
  p (t - 60).to_i
  p (Time.at(100) - Time.at(40))
  p (Time.at(100) - Time.at(40)).class
  p (t + 60).class
end

part "the civil constructors read a numeric string as a number" do
  p Time.utc("2020", "3", "4").year
  p Time.utc("2020", "3", "4").month
  p Time.local("2021", "5").year
end

part "the civil constructors take a rational number of seconds" do
  p Time.utc(2020, 1, 1, 0, 0, Rational(3, 2)).subsec
  p Time.utc(2020, 1, 1, 0, 0, Rational(3, 2)).sec
  p Time.local(2020, 1, 1, 0, 0, Rational(5, 4)).subsec
end

part "the weekday predicates eql and getgm" do
  t = Time.utc(2026, 7, 16, 13, 45, 30)   # Thursday
  p t.sunday?; p t.thursday?; p t.saturday?
  p t.eql?(t); p t.eql?(Time.utc(2020,1,1)); p t.eql?(5)
  x = t.getgm; p x.year
end

part "time at refuses a hash" do
  begin
    Time.at({})
  rescue TypeError => e
    p e.class
  end
end

part "time at takes in as the display offset without shifting" do
  # `Time.at(epoch, in: offset)` attaches a display utc_offset to the
  # absolute instant (no shift, unlike Time.new's local components).

  p Time.at(0, in: "+09:00").utc_offset
  p Time.at(0, in: "-05:00").utc_offset
  p Time.at(0, in: 3600).utc_offset
end

part "time at takes the sub second part as microseconds" do
  p Time.at(1_600_000_000, 500_000).usec
  p Time.at(0, 500_000).subsec
  p Time.at(100, 250_000).nsec
end

part "time at takes the unit of its fractional argument" do
  # Time.at with a unit-scaled fractional second (:millisecond/:microsecond/
  # :nanosecond); the default unit is microseconds.
  p Time.at(0, 500, :millisecond).to_f
  p Time.at(0, 500, :microsecond).to_f
  p Time.at(0, 500, :nanosecond).to_f
  p Time.at(1, 250).to_f

  # MatchData#[] slices the group array with (start, length) or a range.
  md = "2024-01-31".match(/(\d+)-(\d+)-(\d+)/)
  p md[1, 2]
  p md[0, 2]
  p md[1..]
  p md == "2024-01-31".match(/(\d+)-(\d+)-(\d+)/)

  # Float scientific notation zero-pads the exponent to two digits.
  p 5.0e-7
  p 1.0e20
end

part "time at with in shows the same instant at the named" do
  p Time.at(0, in: "+09:00").utc_offset
  p Time.at(0, in: "-05:00").utc_offset
  p Time.at(1_600_000_000, in: "+09:00").hour
end

part "time new takes in as the offset the same as the seventh" do
  # Time.new(..., in: <off>): the keyword is the utc_offset, like the 7th
  # positional. Literal "+HH:MM" resolves at compile time; an Integer
  # expression passes through; missing civil fields default.
  p Time.new(2020, 1, 1, 0, 0, 0, in: "+05:00").utc_offset
  p Time.new(2020, 1, 1, 0, 0, 0, in: "-08:00").utc_offset
  p Time.new(2020, in: "+05:00").utc_offset
  p Time.new(2020, 6, 15, 12, 0, 0, in: "+05:30").strftime("%:z")
  p Time.new(2020, 1, 1, 0, 0, 0, in: 3600).utc_offset
end

part "xmlschema prints the instant as an iso 8601 utc stamp" do
  t = Time.utc(2026, 7, 16, 13, 45, 30)
  p t.xmlschema
end
