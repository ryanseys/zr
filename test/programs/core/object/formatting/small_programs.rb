# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "issue anonymous module inspect" do
  # Two compounding divergences in the default inspect of an anonymous
  # Class/Module: (1) an anonymous Module renders as `#<Class:0x...>` instead
  # of `#<Module:0x...>` -- zr doesn't distinguish the two; (2) the address
  # zr renders is a short sequential counter (`0x40000000`) rather than a
  # real pointer padded to 16 hex digits like every other object's default
  # inspect, so it never matches the golden's `0xADDR` address-normalization
  # even once the Module/Class mislabeling above is fixed.
  m = Module.new
  puts m.to_s
  puts m.inspect
  puts Class.new.inspect
end

part "nil receiver tap then" do
  puts nil.tap { |x| x }.inspect
  puts nil.then { |x| x }.inspect
  p nil.then { |x| x.nil? ? 42 : 0 }
end

part "to s renders the canonical opts body form and inspect the" do
  r = /abc/x
  puts r.to_s
  r2 = /a.c/im
  puts r2.to_s
  puts(/abc/x.inspect)
  puts(/abc/mi.inspect)
end
