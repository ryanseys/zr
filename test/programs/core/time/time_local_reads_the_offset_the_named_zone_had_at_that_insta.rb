ENV["TZ"] = "America/Los_Angeles"
p Time.local(0).utc_offset
p Time.local(2024, 1, 1).utc_offset
# Named time zones: WASI has none, and local time is UTC there, as
# wasi-libc gives it to ruby too.
# zr-test: needs macos linux
