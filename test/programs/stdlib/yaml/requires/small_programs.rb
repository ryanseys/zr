require "yaml"

# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a plain scalar resolves by yaml 1 1 rules so yes is a" do
  # Psych resolves plain scalars by YAML 1.1 rules: yes/no/on/off (any
  # case) are booleans, Null/NULL are nil, 017 is OCTAL 15, 1:02:03 is the
  # sexagesimal 3723, and "1.0e3"/"1E2" stay STRINGS (the 1.1 float form
  # needs a digit after the point). A resolver that applies 1.2 rules to all
  # of these has the Norway problem in both directions.
  # (Found by the 2026-08-24 probe sweep.)
  p YAML.safe_load("[y, Y, yes, Yes, YES, n, no, No, NO, on, On, off, true, false]")
  p YAML.safe_load("[~, null, Null, NULL, '']")
  p YAML.safe_load("[017, 0x1A, 1_000, +5]")
  p YAML.safe_load("t: 1:02:03")
  p YAML.safe_load("[1.0e3, .5, 5., 1E2]")
  p YAML.safe_load("no: 1\nyes: 2").keys
end

part "object to yaml" do
  p({ "x" => 1 }.to_yaml)
  p [1, 2].to_yaml
  p "s".to_yaml
end

part "psych load file and stream" do
  # load_stream returns every document in a multi-document string.
  stream = <<~YAML
    ---
    name: alice
    role: admin
    ---
    name: bob
    role: user
  YAML
  p Psych.load_stream(stream)

  # The block form yields each document in turn.
  names = []
  Psych.load_stream(stream) { |doc| names << doc["name"] }
  p names

  # load_file reads and parses a file's first document.
  path = "/tmp/sp_psych_example.yaml"
  File.write(path, "fruits:\n  - apple\n  - banana\ncount: 2\n")
  p Psych.load_file(path)
  File.delete(path)
end

part "yaml s octal is 017 so the ruby spelling 0o17 loads as a" do
  # YAML's octal scalar is `017`; the Ruby-spelling `0o17` is a plain
  # STRING to psych. zr parses it as octal 15. (Found by the 2026-08-24
  # probe sweep.)
  p YAML.safe_load("w: 0o17")
  p YAML.safe_load("v: 017")
end
