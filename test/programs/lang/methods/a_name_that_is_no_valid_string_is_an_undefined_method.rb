# A name whose bytes are no text of its encoding is a method that nothing
# defines, also where the call gives it as a literal.
def try
  yield
rescue NoMethodError, NameError, EncodingError => e
  puts "#{e.class}: #{e.message}"
end

try { send("\xFF") }
try { __send__("\xFF", 1) }
try { public_send("a\xFF") }
try { "x".send("\xE3\x81") }
try { method("\xFF") }
try { respond_to?("\xFF").then { |answer| p answer } }
try { define_method("\xFF") { 1 } } rescue p($!.class)
try { instance_variable_get("\xFF") }
try { Object.const_get("\xFF") }
try { %w[a].map(&"\xFF".b.to_sym) }
