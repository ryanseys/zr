# Time.new of a day past the end of its month (Feb 30) is a day of the
# next month (vtm_normalize_month_mday), in its fields as in its epoch
# second, in UTC and with a fixed offset.
p Time.new("2026-02-30 00:00:00Z").day
p Time.new(2026, 2, 30, 0, 0, 0, "Z").month
p Time.new("2026-02-31 23:00:00 -05:00").to_i
p Time.new("2026-06-31 12:00:00Z").inspect
