require "date"

# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a bare digit run is read by its length with no validation" do
  # `Date._parse` -- the heuristic scanner `Date.parse`, `DateTime.parse` and
  # `Time.parse` all read their fields out of. Every line here is oracle-verified
  # against ruby, including the KEY ORDER: the hash records fields in the
  # order the cascade found them (weekday, then clock and zone, then the date),
  # so the order is part of the answer.
  #
  # Known divergence: a string with no date in it raises ArgumentError here where
  # ruby raises `Date::Error`, a subclass of it that zr does not model (the date
  # extension is native, with no Ruby half to declare the class in).

  # A bare digit run is read by its LENGTH, with no validation at all.
  p Date._parse("20240115")
  p Date._parse("20240115T103000Z")
  p Date._parse("20240115103000")
  p Date._parse("2000")
  p Date._parse("24")
  p Date._parse("012")
  p Date._parse("12345")
  p Date._parse("1234567")
  p Date._parse("3rd")
  p Date._parse("15th")
end

part "a clock on its own reads its meridian marker or its zone" do
  # `Date._parse` -- the heuristic scanner `Date.parse`, `DateTime.parse` and
  # `Time.parse` all read their fields out of. Every line here is oracle-verified
  # against ruby, including the KEY ORDER: the hash records fields in the
  # order the cascade found them (weekday, then clock and zone, then the date),
  # so the order is part of the answer.
  #
  # Known divergence: a string with no date in it raises ArgumentError here where
  # ruby raises `Date::Error`, a subclass of it that zr does not model (the date
  # extension is native, with no Ruby half to declare the class in).

  # A clock on its own, with a meridian marker or a zone.
  p Date._parse("10:30")
  p Date._parse("10:30:00.5")
  p Date._parse("12:00 pm")
  p Date._parse("12:00 am")
  p Date._parse("1:30pm")
  p Date._parse("23:59:60")
  p Date._parse("10:30 JST")
  p Date._parse("10:30 -0530")
  p Date._parse("10:30 gmt-3")
  p Date._parse("10:30 Eastern Standard Time")
  p Date._parse("10:30 EST5EDT")
end

part "a datetime keeps its clock through parse strptime and new" do
  p DateTime.parse("2024-01-02T03:04:05+00:00").to_s
  p DateTime.strptime("2024-01-02T03:04:05+00:00", "%Y-%m-%dT%H:%M:%S%z").to_s
  p DateTime.new(2024, 1, 2, 3, 4, 5).to_s
  p DateTime.parse("2024-01-02T03:04:05+00:00").hour
end

part "a dot date reads year first or day first by which part" do
  # `Date._parse` -- the heuristic scanner `Date.parse`, `DateTime.parse` and
  # `Time.parse` all read their fields out of. Every line here is oracle-verified
  # against ruby, including the KEY ORDER: the hash records fields in the
  # order the cascade found them (weekday, then clock and zone, then the date),
  # so the order is part of the answer.
  #
  # Known divergence: a string with no date in it raises ArgumentError here where
  # ruby raises `Date::Error`, a subclass of it that zr does not model (the date
  # extension is native, with no Ruby half to declare the class in).

  # Separator forms. A dot date reads year-first or day-first depending on which
  # end carries the four-digit year.
  p Date._parse("2024/01/15")
  p Date._parse("2024.01.15")
  p Date._parse("5.6.2024")
  p Date._parse("31.12.99")
  p Date._parse("7/23")
  p Date._parse("2024/1")
  p Date._parse("12/2024")
  p Date._parse("1/2/3")
end

part "a month name reads in either order with or without a" do
  # `Date._parse` -- the heuristic scanner `Date.parse`, `DateTime.parse` and
  # `Time.parse` all read their fields out of. Every line here is oracle-verified
  # against ruby, including the KEY ORDER: the hash records fields in the
  # order the cascade found them (weekday, then clock and zone, then the date),
  # so the order is part of the answer.
  #
  # Known divergence: a string with no date in it raises ArgumentError here where
  # ruby raises `Date::Error`, a subclass of it that zr does not model (the date
  # extension is native, with no Ruby half to declare the class in).

  # The month-NAME forms, in either order and with or without a year.
  p Date._parse("15 Jan 2024")
  p Date._parse("Jan 15 2024")
  p Date._parse("January 15, 2024")
  p Date._parse("15-Jan-2024")
  p Date._parse("Aug 31")
  p Date._parse("Aug 2000")
  p Date._parse("Aug 3rd 2000")
  p Date._parse("Jan '99")
  p Date._parse("'99 Jan 15")
  p Date._parse("Aug")
end

part "a week date and an ordinal date read as the other" do
  # `Date._parse` -- the heuristic scanner `Date.parse`, `DateTime.parse` and
  # `Time.parse` all read their fields out of. Every line here is oracle-verified
  # against ruby, including the KEY ORDER: the hash records fields in the
  # order the cascade found them (weekday, then clock and zone, then the date),
  # so the order is part of the answer.
  #
  # Known divergence: a string with no date in it raises ArgumentError here where
  # ruby raises `Date::Error`, a subclass of it that zr does not model (the date
  # extension is native, with no Ruby half to declare the class in).

  # The other calendars ISO 8601 spells: a week date and an ordinal date.
  p Date._parse("2024-W03-1")
  p Date._parse("2024-015")
end

part "an iso 8601 timestamp records its fields in the shapes one" do
  # `Date._parse` -- the heuristic scanner `Date.parse`, `DateTime.parse` and
  # `Time.parse` all read their fields out of. Every line here is oracle-verified
  # against ruby, including the KEY ORDER: the hash records fields in the
  # order the cascade found them (weekday, then clock and zone, then the date),
  # so the order is part of the answer.
  #
  # Known divergence: a string with no date in it raises ArgumentError here where
  # ruby raises `Date::Error`, a subclass of it that zr does not model (the date
  # extension is native, with no Ruby half to declare the class in).

  # ISO 8601, in the shapes a timestamp actually arrives in.
  p Date._parse("2024-01-15")
  p Date._parse("2024-01-15T10:30:00Z")
  p Date._parse("2024-01-15T10:30:00+09:00")
  p Date._parse("2024-01-15T10:30:00.123456+09:00")
  p Date._parse("2024-01-15 10:30:00 UTC")
  p Date._parse("2024-01-15T10:30")
  p Date._parse("2001-02-03T04:05:06.123456789")
  p Date._parse("2024-01-15T10:30:00,5Z")
end

part "and move whole months clamping to the last day the month" do
  d = Date.new(2024, 1, 31)
  p (d >> 1).to_s
  p (d >> 12).to_s
  p (d << 1).to_s
  p (d << 13).to_s
end

part "commentary in parentheses is dropped as rfc 2822 allows" do
  # `Date._parse` -- the heuristic scanner `Date.parse`, `DateTime.parse` and
  # `Time.parse` all read their fields out of. Every line here is oracle-verified
  # against ruby, including the KEY ORDER: the hash records fields in the
  # order the cascade found them (weekday, then clock and zone, then the date),
  # so the order is part of the answer.
  #
  # Known divergence: a string with no date in it raises ArgumentError here where
  # ruby raises `Date::Error`, a subclass of it that zr does not model (the date
  # extension is native, with no Ruby half to declare the class in).

  # Commentary in parentheses is dropped, as RFC 2822 allows.
  p Date._parse("2024-01-15 (a comment) 10:30")
  p Date._parse("  2024-01-15  ")
end

part "julian gregorian and start report the reform day the date" do
  d = Date.new(2024, 2, 29)
  p d.julian?
  p d.gregorian?
  p d.start
  p Date::ENGLAND
  p Date::ITALY
  p d.england.to_s
  p d.italy.to_s
end

part "next month off the 31st lands on the last day the month" do
  d = Date.new(2024, 1, 31)
  p d.next_month.to_s
  p d.prev_month.to_s
  p d.next_year.to_s
  p d.prev_year.to_s
  p d.next_month(2).to_s
end

part "nothing recognisable answers an empty hash rather than" do
  # `Date._parse` -- the heuristic scanner `Date.parse`, `DateTime.parse` and
  # `Time.parse` all read their fields out of. Every line here is oracle-verified
  # against ruby, including the KEY ORDER: the hash records fields in the
  # order the cascade found them (weekday, then clock and zone, then the date),
  # so the order is part of the answer.
  #
  # Known divergence: a string with no date in it raises ArgumentError here where
  # ruby raises `Date::Error`, a subclass of it that zr does not model (the date
  # extension is native, with no Ruby half to declare the class in).

  # Nothing recognisable answers an empty hash rather than raising -- which is
  # what lets `Time.parse` report its own error.
  p Date._parse("")
  p Date._parse("garbage")
  p Date._parse("Sat")
  p Date._parse("sunday")
end

part "rfc3339 httpdate xmlschema and jisx0301 each render the" do
  d = Date.new(2024, 2, 29)
  p d.rfc3339
  p d.httpdate
  p d.xmlschema
  p d.jisx0301
end

part "rfc 2822 and http date record the weekday name they carry" do
  # `Date._parse` -- the heuristic scanner `Date.parse`, `DateTime.parse` and
  # `Time.parse` all read their fields out of. Every line here is oracle-verified
  # against ruby, including the KEY ORDER: the hash records fields in the
  # order the cascade found them (weekday, then clock and zone, then the date),
  # so the order is part of the answer.
  #
  # Known divergence: a string with no date in it raises ArgumentError here where
  # ruby raises `Date::Error`, a subclass of it that zr does not model (the date
  # extension is native, with no Ruby half to declare the class in).

  # RFC 2822 and HTTP-date, whose weekday name is recorded and then ignored.
  p Date._parse("Mon, 15 Jan 2024 10:30:00 +0900")
  p Date._parse("Fri, 15 Jan 2024 10:30:00 GMT")
  p Date._parse("Sat, 03 Feb 2024 04:05:06 -0000")
  p Date._parse("Thu Nov 29 14:33:20 2001")
  p Date._parse("Wed, 15 May 2024")
end

part "the zone table offset is filled from answers each spelling" do
  # `Date._parse` -- the heuristic scanner `Date.parse`, `DateTime.parse` and
  # `Time.parse` all read their fields out of. Every line here is oracle-verified
  # against ruby, including the KEY ORDER: the hash records fields in the
  # order the cascade found them (weekday, then clock and zone, then the date),
  # so the order is part of the answer.
  #
  # Known divergence: a string with no date in it raises ArgumentError here where
  # ruby raises `Date::Error`, a subclass of it that zr does not model (the date
  # extension is native, with no Ruby half to declare the class in).

  # The zone table `:offset` is filled from, exercised through the scanner (CRuby
  # keeps `zone_to_diff` to itself, so there is no public row to call directly).
  ["+09:00", "-0530", "UTC", "PST", "CEST", "A", "Y", "nowhere"].each do |z|
    p [z, Date._parse("10:30 #{z}")[:offset]]
  end
end

part "to date to datetime and to time each keep the day they" do
  d = Date.new(2024, 2, 29)
  p d.to_date.to_s
  p d.to_datetime.to_s
  p d.to_time.strftime("%Y-%m-%d %H:%M:%S")
end

part "upto downto and step walk the days between two dates" do
  d = Date.new(2024, 2, 27)
  p d.upto(Date.new(2024, 3, 1)).map(&:to_s)
  p Date.new(2024, 3, 1).downto(d).map(&:to_s)
  p d.step(Date.new(2024, 3, 4), 2).map(&:to_s)
end
