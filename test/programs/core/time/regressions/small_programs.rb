# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a frozen time answers utc when it is already utc and names" do
  t = Time.at(0).utc.freeze
  p t.utc.equal?(t), t.gmtime.equal?(t), t.year, t.inspect
  begin; t.localtime; rescue => e; p e.class, e.message; end
  l = Time.at(0).localtime("+09:00").freeze
  begin; l.localtime("+09:00"); rescue => e; p e.class, e.message; end
  begin; l.utc; rescue => e; p e.class, e.message; end
  p l.hour, l.to_a.size, l.strftime("%Y")
  u = Time.utc(2000, 1, 2).freeze
  p u.utc.year, u.getlocal("+01:00").hour, (u + 1).frozen?, u.round.frozen?
end

part "floor ceil and round take the number of sub second digits" do
  t = Time.at(1234567890.123456789)
  p t.floor(1).nsec
  p t.floor(3).nsec
  p t.ceil(3).nsec
  p t.round(3).nsec
  p t.round(0).nsec
  p t.round(0).sec
  p t.ceil(0).sec
  p t.floor(2).class
  u = Time.at(1000000000.9999999)
  p u.ceil(1).nsec
  p u.round(6).nsec
end

part "getlocal and localtime take an offset as seconds or as hh" do
  t = Time.utc(2001, 2, 3, 4, 5, 6)
  puts t.getlocal(3600).utc_offset
  puts t.getlocal(3600).hour
  puts t.getlocal("+09:00").utc_offset
  puts t.getlocal("+09:00").hour
  puts t.getlocal("-05:00").utc_offset
  puts t.getlocal(-18000).hour
  l = t.localtime(7200)
  puts l.utc_offset
  puts l.hour
end

part "iso8601 takes the number of fractional digits to print" do
  t = Time.utc(2001, 2, 3, 4, 5, 6, 500000)
  puts t.iso8601
  puts t.iso8601(3)
  puts t.iso8601(6)
  t2 = Time.utc(2001, 2, 3, 4, 5, 6, 123456)
  puts t2.iso8601(3)
  puts t2.iso8601(9)
end

part "strftime takes the and flags to trim or pad a field" do
  t = Time.utc(2001, 2, 3, 4, 5, 6)
  puts t.strftime("%-d/%-m")
  puts t.strftime("%_d")
  puts t.strftime("%-H:%-M:%-S")
  puts t.strftime("%_m")
  puts t.strftime("%d/%m")
  t2 = Time.utc(2001, 12, 25, 14, 0, 0)
  puts t2.strftime("%-d %-m %-H")
  puts t2.strftime("%-M")
end

part "the time constructors take a fractional number of" do
  puts Time.utc(2001,2,3,4,5,6,500.5).nsec
  puts Time.gm(2001,2,3,4,5,6,250000.5).nsec
  puts Time.utc(2001,2,3,4,5,6,500).nsec
  u = 123.5
  puts Time.utc(2001,2,3,4,5,6,u).nsec
end

part "the time constructors take a rational number of seconds" do
  p Time.utc(2020,1,1,0,0,0, Rational(1,2)).nsec
  p Time.utc(2020,1,1,0,0,0, Rational(1,4)).nsec
  p Time.gm(2020,1,1,0,0,0, Rational(3,2)).nsec
  p Time.local(2020,1,1,0,0,0, Rational(1,2)).nsec
  p Time.utc(2020,1,1,0,0,0, Rational(1,2))
end

part "time at keeps the fraction of a float epoch" do
  c = Time.at(1_600_000_000.5)
  p c.utc.to_f
end

part "time deconstruct keys answers every field or only the ones" do
  t = Time.utc(2026, 7, 16, 13, 45, 30)
  p t.deconstruct_keys(nil)
  p t.deconstruct_keys([:zone])
end

part "xmlschema takes the number of fractional digits to print" do
  t = Time.utc(2001, 2, 3, 4, 5, 6, 500000)
  puts t.xmlschema
  puts t.xmlschema(3)
  puts t.xmlschema(6)
end
