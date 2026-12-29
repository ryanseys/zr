# A signal can come while the main thread is ready to run and does not
# wait. A handle_interrupt mask holds its exception back until the block
# ends, also when nothing in the block looks for signals after it came.
def held_back(signal)
  Thread.handle_interrupt(SignalException => :never) do
    sender = Thread.new { Process.kill(signal, $$) }
    Thread.pass
    sender.join
    puts "held back"
  end
rescue SignalException => e
  p [e.class, e.message, e.backtrace_locations.first.label]
end

held_back(:HUP)
held_back(:INT)

# A command of Signal.trap needs no exception, so no mask holds it back.
trap(:USR1) { puts "trapped" }
Thread.handle_interrupt(SignalException => :never) do
  sender = Thread.new { Process.kill(:USR1, $$) }
  Thread.pass
  sender.join
end
puts "after the mask"
