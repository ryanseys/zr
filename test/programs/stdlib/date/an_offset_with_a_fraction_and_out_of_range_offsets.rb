require "date"
def try = (p yield) rescue puts("#{$!.class}: #{$!.message}")
%w[+9.5 +09.25 +9,5 -9.123456 +2360 +235959 +12345 +123 UTC+9.5 +9:60 +24 +24.5 +25:00].each do |zone|
  try { DateTime.parse("2001-02-03T04:05:06#{zone}").to_s }
  try { DateTime.new(2001, 2, 3, 4, 5, 6, zone).to_s }
  try { Date._parse("2001-02-03 04:05 #{zone}") }
end
day = Date.new(2001, 2, 3)
try { day + 0.5 }
try { day.next_day(1.5) }
try { Date.valid_date?(2001, 2, 3.5) }
try { Date.parse("a" * 200) }
try { day.marshal_load([0, 2_451_944, 86_400, 0, 0, 2_299_161.0]) }
try { Marshal.load(Marshal.dump(DateTime.new(10**9, 1, 2, 3, 4, 5.5))).to_s }
