def thrower; throw :done, [1, 2]; end
p catch(:done) { thrower }
outer = Object.new; inner = Object.new
p (catch(outer) { catch(inner) { throw outer, :to_outer }; :nr })
begin
  throw :nope, 5; puts "WRONG"
rescue UncaughtThrowError => e
  puts e.message
end
catch(:gone) { }
begin
  throw :gone
rescue UncaughtThrowError => e
  puts "gone: #{e.message}"
end

# The error takes its message as it is, and to_s formats the tag into it.
def shown
  p yield
rescue ArgumentError, TypeError => e
  p [e.class, e.message]
end
shown { UncaughtThrowError.new("t", 2, "%s and %%").to_s }
shown { UncaughtThrowError.new("t", 2).to_s }
shown { UncaughtThrowError.new("t", 2, 3).message }
shown { UncaughtThrowError.new("t", 2, "a %s %s").message }
shown { UncaughtThrowError.new("t", 2, "a", "b") }
shown { UncaughtThrowError.new("t") }
