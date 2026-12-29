# The linked binary's real `main`: argv reaches ARGV without the program name,
# and the environment block reaches ENV.
p ARGV
puts ENV.fetch("ZR_TEST_AOT_SMOKE")
puts ENV.key?("ZR_TEST_AOT_SMOKE_MISSING")
# zr-test: env ZR_TEST_AOT_SMOKE=on
