require "yaml"

# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a merge key splices the referenced mapping in as an alias" do
  # The `<<` merge key splices the referenced mapping(s) into the host
  # mapping -- single alias, alias list, and inline mapping forms. zr
  # keeps a literal "<<" key (with the earlier alias bug feeding it nil).
  # (Found by the 2026-08-24 probe sweep.)
  p YAML.safe_load("base: &b {x: 1, y: 2}\nchild:\n  <<: *b\n  y: 9", aliases: true)
  p YAML.safe_load("a: &a {x: 1}\nb: &b {y: 2}\nc:\n  <<: [*a, *b]\n  z: 3", aliases: true)
  p YAML.safe_load("c:\n  <<: {x: 1}\n  y: 2")
end

part "binary string survives a yaml round trip" do
  # A BINARY string is not valid UTF-8, so YAML carries it as a `!!binary`
  # base64 scalar and loads it back byte-for-byte. zr's round trip answers a
  # string that no longer equals the one it dumped.
  #
  # Carved out of tests/probe_roundtrip.rb ("yaml:string_binary").

  s = "\xff\xfe".b
  back = YAML.unsafe_load(YAML.dump(s))
  puts back == s
  puts back.encoding
  puts back.bytes.inspect
end

part "nested collection as a mapping value ends its turn" do
  # A collection that is the value of a mapping key takes that key's turn, so the
  # next node is a key again; a collection as a key shares its `?` line.

  puts({"a"=>[1,nil,true],"b"=>{"c"=>1, "e" => {"f" => [2]}}, "d" => "x"}.to_yaml)
  puts [{"a"=>{"b"=>[1]}, "g" => 3}, 2].to_yaml
  puts({[1, 2] => {"x" => 1}, "y" => []}.to_yaml)
  p YAML.load({"a"=>[1],"b"=>{"c"=>1}}.to_yaml)
  puts({{"a"=>1, "b"=>2} => [3, {"z"=>1}], [[1]] => 1, "k" => {[1] => {[2] => 3}}}.to_yaml)
  puts [[[1, 2]], {"a" => {"b" => [[1]]}}].to_yaml
  a = [1]
  puts({"p" => a, "q" => a, "r" => {"s" => a}}.to_yaml)
end

part "psych version constant" do
  p Psych::VERSION.class
  p Psych.const_defined?(:VERSION)
end
