# Exception#to_s calls itself here with no Ruby code between the calls.
# The error comes at once, and its backtrace has each call.
[RuntimeError, KeyError, NameError, UncaughtThrowError].each do |type|
  e = type.allocate
  e.send(:initialize, *(type == UncaughtThrowError ? [:tag, 1] : []), e)
  %i[to_s message inspect detailed_message full_message].each do |name|
    e.send(name)
  rescue SystemStackError, TypeError => error
    puts "#{type}##{name}: #{error.class}: #{error.message}", error.backtrace.size > 1000
  end
end
