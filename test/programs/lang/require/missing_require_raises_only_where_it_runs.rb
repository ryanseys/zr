# A require of a file that is not there raises LoadError where it runs,
# as in ruby; one that never runs costs nothing.
if false
  require "zz_missing_library_one"
end

def never_called = require("zz_missing_library_two")

require "zz_missing_library_three" if ENV["ZZ_NOT_SET_ANYWHERE"]

begin
  require "zz_missing_library_four"
rescue LoadError => e
  p [e.class, e.message, e.path]
end

# So does a name that no file can have. A `~` is a home only for require.
def refusal
  yield
rescue ArgumentError, LoadError => e
  p e.class
end

refusal { require "zz\0a" }
refusal { require "zz\xffa" }
refusal { require "~xyz_no_such_user/a" }
refusal { require_relative "~/zz_a" }
refusal { autoload :Zz, "zz\0a" }

puts "reached"
require_relative "zz_missing_relative_file"
puts "not reached"
# zr-test: exit 1
