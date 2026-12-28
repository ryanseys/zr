require "rbs"
source = <<~RBS
  module A : singleton(B), _Each[Integer]
    def a: () -> "\\x41\\u00E9"
  end
RBS
_, _, declarations = RBS::Parser.parse_signature(source)
mod = declarations.first
p mod.self_types.map { [_1.class, _1.to_s] }
puts RBS::Parser.parse_type('"\\x4F\\q\\101"').literal
[ "module A : singleton(b)\nend", "class A[]\nend" ].each do |text|
  RBS::Parser.parse_signature(text)
  puts "parsed"
rescue RBS::ParsingError => e
  puts e.message
end
