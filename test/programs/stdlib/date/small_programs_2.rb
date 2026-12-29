# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "strftime case flags" do
  # `%#` changes a field's case as a whole -- all-uppercase becomes lowercase,
  # anything else becomes uppercase -- rather than swapping it per character.
  # Per-character swapcase gives "jANUARY" for "January", but CRuby answers
  # "JANUARY". Only fields that are already uppercase (%p, %Z) agree.
  t = Time.at(0).utc
  p t.strftime("%#B")
  p t.strftime("%#b")
  p t.strftime("%#A")
  p t.strftime("%#a")
  p t.strftime("%#p")
  p t.strftime("%#P")
  p t.strftime("%#Z")
  p t.strftime("%#j")
  p t.strftime("%^a")
  p t.strftime("%^B")
end

part "time strftime directives" do
  t = Time.utc(2026, 7, 16, 13, 45, 30) + 0.123456789
  p t.strftime("%P")   # lowercase am/pm
  p t.strftime("%L")   # milliseconds
  p t.strftime("%6N")  # fractional seconds, 6 digits
  p t.strftime("%^A")  # upcase flag
  p t.strftime("%3S")  # width modifier
  p t.strftime("%+")   # not a Time#strftime directive in CRuby
  p t.strftime("%10Y") # width modifier on %Y
  p Time.utc(2026, 7, 16).strftime("%:z")  # colon offset
end

part "time strftime directives 2" do
  # `strftime`'s directive table, including Ruby's `-`/`_` padding flags and
  # the verbatim-unknown-directive rule.

  t = Time.at(1700000000).getutc
  puts t.strftime("%Y-%m-%d %H:%M:%S")
  puts t.strftime("%F %T")
  puts t.strftime("%a %A %b %B")
  puts t.strftime("%j %u %w %p %I")
  puts t.strftime("%z %Z")
  puts t.strftime("%y %C %s")
  puts t.strftime("100%% literal")
  puts t.strftime("%Q")
  jan = Time.at(1704067200).getutc
  puts jan.strftime("%m|%-m|%_m")
end

part "time strftime epoch zone" do
  t = Time.utc(2026, 7, 16, 13, 45, 30)
  p t.strftime("%z")   # zone offset
  p t.strftime("%s")   # seconds since epoch
  p t.to_i             # correct epoch seconds, for comparison
end

part "time strftime z minimal" do
  # %:::z collapses the UTC offset to the minimal precision that loses nothing;
  # a fixed-offset time (Time.at in:) reports its own offset.
  t = Time.utc(2026, 7, 16, 13, 45, 30)
  p t.strftime("%:z")
  p t.strftime("%::z")
  p t.strftime("%:::z")
  p Time.at(0, in: "+05:30").strftime("%:::z")
  p Time.at(0, in: "+05:00").strftime("%:::z")
  p Time.at(0, in: "-08:00").strftime("%:::z")
  # bare %z comes from the receiver's own offset, never C strftime's tm_gmtoff
  # (platform-varying; macOS reported the machine-local zone for a UTC receiver)
  p t.strftime("%z")
  p Time.at(0, in: "+05:30").strftime("%z")
  p Time.at(0, in: "-08:00").strftime("%z")
end
