module Moved
  class Made
    FROM = :the_file
  end
  100.times { |i| const_set("OTHER#{i}", i) }
end
