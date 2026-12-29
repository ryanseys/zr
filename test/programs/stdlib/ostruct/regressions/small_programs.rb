require "ostruct"

# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a frozen openstruct refuses a new member by either" do
  o = OpenStruct.new(a: 1)
  p o.frozen?
  o.b = 2
  p o.b
  o.freeze
  p o.frozen?
  begin
    o.c = 3
    puts "no raise (member)"
  rescue FrozenError
    puts "member frozen"
  end
  begin
    o[:d] = 4
    puts "no raise (index)"
  rescue FrozenError
    puts "index frozen"
  end
  p o.a
  p o.b
end

part "openstruct inspect lists the members it has when it is" do
  o = OpenStruct.new
  o.x = 1
  puts o.inspect
  o.y = "hi"
  puts o.inspect
  o2 = OpenStruct.new(a: 1, b: 2)
  puts o2.inspect
  # stored result keeps its snapshot (no dangling / later-mutation bleed)
  o3 = OpenStruct.new(a: 1)
  s = o3.inspect
  o3.b = 2
  puts s
  puts o3.to_s
end

part "openstruct new takes a hash held in a variable" do
  hash = {a: 1}
  object = OpenStruct.new(hash)
  raise unless object[:a] == 1
  puts "ok3194"
end
