# An exit handler that raises leaves its error in `$!` for the handlers
# that run after it, as rb_ec_exec_end_proc does, for END and at_exit.
$stderr = $stdout
at_exit { puts "at_exit: #{$!.message}" }
END { puts "END: #{$!.message}" }
at_exit { raise "second" }
at_exit { raise "first" }
# A handler that rescues an error of its own has none in `$!` after it, and
# the next handler sees the program's again.
at_exit { puts "then: #{$!.message}" }
at_exit do
  begin
    raise "own"
  rescue => e
    puts "own: #{$!.message}, its cause: #{e.cause.message}"
  end
  p $!
end
raise "of the program"
# zr-test: exit 1
