require "date"

# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a range of dates iterates through succ" do
  # A Range of Dates iterates via #succ (`to_a`, `each`, `step`); zr
  # raises TypeError "can't iterate from Date". (Found by the 2026-08-24
  # probe sweep.)
  r = Date.new(2001, 1, 1)..Date.new(2001, 1, 3)
  p r.to_a.length
  p r.map(&:day)
end

part "ctime and asctime answer the c library form of the date at" do
  d = Date.new(2024, 2, 29)
  p d.ctime
  p d.asctime
end

part "cwday cweek and cwyear answer the iso commercial date" do
  d = Date.new(2024, 2, 29)
  p d.cwday
  p d.cweek
  p d.cwyear
  p Date.new(2021, 1, 1).cwyear
end

part "jd mjd ld ajd amjd and day fraction answer the day" do
  d = Date.new(2024, 2, 29)
  p d.jd
  p d.mjd
  p d.ld
  p d.ajd
  p d.amjd
  p d.day_fraction
end

part "monday through sunday answer for the day the date names" do
  d = Date.new(2024, 2, 29)
  p d.monday?
  p d.thursday?
  p d.friday?
  p d.saturday?
  p d.sunday?
end

part "strftime directive surface" do
  # The whole `strftime` directive table for both engines. `Time` and `date`
  # share one renderer, and differ in exactly two places: `date` adds `%Q`/`%+`,
  # and a trailing incomplete directive is an ArgumentError for Time where
  # `date` echoes it.
  t = Time.utc(2024, 2, 29, 5, 7, 9, 123456)
  ["%c","%x","%X","%D","%F","%T","%R","%r","%v","%s","%L","%3L","%6L","%9L","%N","%3N",
   "%Y %C %y %m %d %e %j %H %k %I %l %M %S %p %P %u %w %a %A %b %B %h %Z %z %:z %::z",
   "%U %W %V %G %g","%Ey %EY %Od %Om %OH %Ec %EX","%-e|%0e|%_e|%-k|%0k|%-l|%0l",
   "%^a %#A %^Z %#p","%10a|%-10a|%010d","%%","%n%t"].each { |f| p t.strftime(f) }
  ["%","%Y%","%-","abc%","%E","%O"].each { |f| begin; p t.strftime(f); rescue => e; p [e.class, e.message]; end }
  d = Date.new(2024,2,29)
  ["%c","%x","%v","%Ey %Od","%","%Y%","%L","%N","%s","%Q","%+"].each { |f| p d.strftime(f) }
end

part "time converts to a gregorian date and datetime" do
  t = Time.new(2024, 1, 2, 3, 4, 5.25r, "+05:30")
  p t.to_date, t.to_date.start
  p t.to_datetime, t.to_datetime.offset
  p Time.utc(1500, 3, 1).to_date, Time.utc(1500, 3, 1).to_datetime
  p t.to_time.equal?(t)
end
