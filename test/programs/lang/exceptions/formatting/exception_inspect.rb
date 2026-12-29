class SubIns < StandardError; end
p(SubIns.new("m").inspect)
i = SubIns.new("m").inspect
p i
p(RuntimeError.new("m").inspect)
p(StandardError.new.inspect)
p(SubIns.new.inspect)
begin
  raise SubIns, "z"
rescue => e
  p e.inspect
end
p [RuntimeError.new("boxed")].first.inspect

# A `to_s` that gives no String, or an object whose own `to_s` gives none:
# inspect shows the address form (rb_obj_as_string).
class Odd < StandardError
  def initialize(text) = @text = text
  def to_s = @text
end
module Odder
  def self.to_s = 5
end
[5, nil, Odder, :"a\nb"].each { |text| puts Odd.new(text).inspect.sub(/0x\h+/, "0x") }
