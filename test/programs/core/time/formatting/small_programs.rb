# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a fixed instant read in utc answers every civil field the" do
  # A fixed instant read in UTC -- zone-independent, so these are safe to
  # assert on any machine. Oracle-read for epoch 1700000000.

  t = Time.at(1700000000).getutc
  puts t.to_s
  p [t.year, t.month, t.day, t.hour, t.min, t.sec]
  p [t.wday, t.yday]
  p t.to_i
  p t.utc?
  p t.zone
  p t.utc_offset
  p [t.monday?, t.tuesday?]
  puts Time.at(0).getutc.to_s
end

part "a negative year pads to four digits after the sign" do
  p Time.utc(-1).to_s
  p Time.gm(-1).to_s
  p Time.utc(-12).to_s
  p Time.utc(1).to_s
end

part "a utc string and a numeric 00 00 render alike but disagree" do
  # Time.at(Time) copies the instant; the 10-arg to_a order; the string
  # form (offset / UTC / local / fractional); and UTC vs a numeric +00:00
  # (which render differently and disagree on #utc?).

  p Time.at(Time.at(55)).to_i
  p Time.at(Time.at(1.5)).nsec
  p Time.utc(1, 15, 20, 1, 1, 2000, 0, 0, 0, 0).inspect
  t = Time.new("2021-12-25 10:00:00 +09:00")
  p t.utc_offset
  p t.inspect
  u = Time.new("2021-12-25 10:00:00 UTC")
  p u.utc?
  p u.inspect
  f = Time.new("2021-12-25 10:00:00.5 +00:00")
  p f.nsec
  p f.utc?
  p f.inspect
end

part "a year under four digits zero pads in to s inspect and y" do
  [[1, 1, 1], [9, 2, 3], [99, 3, 4], [999, 12, 31], [1000, 1, 1],
   [2024, 1, 1], [10000, 1, 1]].each do |y, m, d|
    t = Time.utc(y, m, d)
    puts [t.to_s, t.inspect, t.strftime("%Y"), t.year, t.strftime("%Y-%m-%d")].join(" | ")
  end

  t = Time.utc(1, 6, 15, 12, 30, 45)
  p t.to_s
  p t.strftime("%Y/%m/%d %H:%M:%S")

  p Time.utc(99, 1, 1).year
  p Time.utc(99, 1, 1).year.to_s

  p Time.utc(10000, 1, 1).strftime("%Y")

  p Time.utc(1, 1, 1, 0, 0, 0).inspect
end

part "inspect shows the sub second digits with the trailing" do
  # `inspect` shows sub-second digits (trailing zeros trimmed); `to_s` never
  # does.

  t = Time.at(1700000000.5).getutc
  puts t.inspect
  puts t.to_s
  puts Time.at(1700000000).getutc.inspect
end

part "strftime arithmetic and the epoch readers answer without a" do
  # The time library is linked: parsing, arithmetic and formatting all work
  # without a system ruby.
  t = Time.at(1_700_000_000).utc
  puts t.strftime("%Y-%m-%d %H:%M:%S %Z")
  puts (t + 86_400).strftime("%A")
  puts t.to_i, t.usec
  puts Time.utc(2026, 9, 2).yday
end

part "time new tells an unparseable string from one carrying no" do
  [["garbage", "can't parse"], ["2021-12-25", "no time information"]].each do |s, _|
    begin
      Time.new(s)
    rescue ArgumentError => e
      puts "#{e.class}: #{e.message}"
    end
  end
end

part "to s renders yyyy mm dd hh mm ss zzzz with no fraction" do
  # Time#to_s renders the "YYYY-MM-DD HH:MM:SS +ZZZZ" form (no subsecond
  # fraction). Use .utc for a timezone-independent, deterministic string.
  t = Time.at(1700000000).utc
  puts t.to_s
  puts t.to_s.length > 0
end
