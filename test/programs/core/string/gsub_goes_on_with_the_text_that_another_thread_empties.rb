# A text with a broken byte takes the walk of `gsub` that gives other threads
# a turn between two matches. What they do to the text changes nothing.
text = "\xff#{"xa" * 400_000}"
want = "\xff#{"xb" * 400_000}"
emptied = Thread.new { sleep 0.01; text.replace("") }
p text.gsub("a", "b") == want
emptied.join
p text
# zr-test: needs fibers
