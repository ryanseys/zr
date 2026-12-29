require "json"

# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a generate and parse round trip holds and symbolize names" do
  # The json extension links into the binary: generation and parsing both run
  # native code the link line has to carry.
  doc = { "name" => "zr", "tags" => %w[ruby aot], "n" => 42, "ok" => true, "nil" => nil }
  text = JSON.generate(doc)
  puts text
  p JSON.parse(text) == doc
  puts JSON.pretty_generate("a" => [1, 2])
  p JSON.parse('{"deep":{"list":[1,2,3]}}', symbolize_names: true)
end

part "generate parse and pretty generate answer what ruby s json" do
  puts JSON.generate({"a" => 1, "b" => [2, 3.5, nil, true]})
  puts JSON.parse('{"x":[1,2,3]}').inspect
  puts JSON.pretty_generate({"k" => [1, 2]})
end

part "generate refuses nan and infinity unless allow nan says" do
  begin
    JSON.generate({ "a" => Float::NAN })
  rescue JSON::GeneratorError => e
    p e.class
  end
  begin
    JSON.generate({ "a" => Float::INFINITY })
  rescue JSON::GeneratorError => e
    p e.class
  end
  p JSON.generate({ "a" => Float::NAN }, allow_nan: true)
end

part "hash variant eq" do
  # Hashes compare by VALUE across storage variants, like arrays: Ruby has one
  # Hash, and a hash built at run time (JSON.parse) equals the same pairs
  # written as a literal. `.class` on each one prints `Hash`.
  a = JSON.parse('{"k": 1}')
  b = { "k" => 1 }
  p a == b
  p b == a
  p a != b
  puts a.class
  p JSON.parse('{"k": "s", "n": [1, 2]}') == { "k" => "s", "n" => [1, 2] }
  p JSON.parse('{"k": 1}') == { "k" => 2 }
  p JSON.parse('{"k": 1}') == { "j" => 1 }
  p JSON.parse('{"k": 1}') == { "k" => 1, "j" => 2 }
  p JSON.parse('{"k": 1}') == [1]
  p JSON.parse('{"k": 1}') == { "k" => 1.0 }   # 1 == 1.0
end

part "input nested too deep raises json nestingerror and max" do
  # JSON's depth control: too-deep input raises JSON::NestingError (a
  # distinct class rescue code depends on), and `max_nesting:` bounds the
  # parse. (Found by the 2026-08-24 probe sweep.)
  begin
    JSON.parse("[" * 200 + "]" * 200)
  rescue JSON::NestingError => e
    puts "#{e.class}: #{e.message}"
  end
  begin
    p JSON.parse("[[[1]]]", max_nesting: 2)
  rescue JSON::NestingError => e
    puts "#{e.class}: #{e.message}"
  end
end

part "parse with freeze true freezes the containers the strings" do
  a = JSON.parse('[1, "s", {"k": "v"}]', freeze: true)
  p a.frozen?
  p a[1].frozen?
  p a[2].frozen?
  p a[2].keys.first.frozen?
end
