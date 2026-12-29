# at_exit takes a block or a lambda; a `return` in one ends it, and the
# other blocks still run.
at_exit { puts :last }
at_exit { return }
at_exit { [1].each { return } }
at_exit { puts :third }
at_exit(&-> { return 5 })
at_exit { eval("return") }
at_exit { [1, 2].each { |v| break if v == 1 } }
at_exit do
  begin
    return
  ensure
    puts :ensure
  end
end
def m = at_exit { return 5 }
m
def n
  at_exit { puts :from_a_method }
  at_exit { [3].each { |v| return v } }
end
n
END { return }
puts :main
# zr-test: exit 1
# zr-test: needs macos linux
