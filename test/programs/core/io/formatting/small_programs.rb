# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "file read count" do
  # IO#read(n) reads up to n bytes from the current position, advancing it,
  # and returns nil at EOF. The no-arg form reads the rest of the file.
  path = "file_read_count_tmp.dat"
  File.delete(path) if File.exist?(path)

  File.open(path, "w") { |f| f.print "ABCDEFGHIJ" }

  f = File.open(path, "r")
  puts f.read(5).inspect
  puts f.read(5).inspect
  puts f.read(5).inspect
  f.close

  g = File.open(path, "r")
  puts g.read(3).inspect
  puts g.read.inspect
  g.close

  File.delete(path) if File.exist?(path)
end

part "print puts expression and kinds" do
  # print renders Array/Hash/objects via to_s (it compile-errored on an Array
  # and printed blank for objects); puts/print compose as expressions
  # returning nil, like p.
  print [1, 2, 3]
  print "\n"
  print({ a: 1 })
  print "\n"
  print 1..3
  print "\n"
  x = puts("hi")
  p x
  r = print("a")
  puts
  p r
  puts (puts 7)
end

part "splat print builtins" do
  # Splat into the print builtins and format expands the array elements.
  a = [1, 2, 3]
  puts(*a)
  print(*a)
  puts
  p(*a)
  args = ["%d-%d", 3, 4]
  puts format(*args)
  b = ["x", :y, [7, 8]]
  puts(*b)
end
