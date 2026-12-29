# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "file absolute path is true only for a path that starts at" do
  p File.absolute_path?("/a/b")
  p File.absolute_path?("a/b")
  p File.absolute_path?("./x")
end

part "file binread directory error" do
  begin
    File.binread(".")
    puts "binread string succeeded"
  rescue => e
    puts e.class
    puts e.message.include?("Is a directory")
  end

  begin
    File.binread(".").bytes
    puts "binread bytes succeeded"
  rescue => e
    puts e.class
    puts e.message.include?("Is a directory")
  end
end

part "file birthtime answers a time" do
  path = "/tmp/spinel_issue_2985.txt"
  File.write(path, "hello")
  t = File.birthtime(path)
  puts t.class
  puts t.is_a?(Time)
  File.delete(path)
end

part "file class methods int recv" do
  # `File.readable?` and `File.binwrite`, plus `Array#pack("C*")`
  # on an Integer array, which is the inverse of `String#bytes`.
  #
  # The shape comes from optcarrot's battery-save code path:
  #   `return unless File.readable?(sav)` and
  #   `File.binwrite(sav, @wrk.pack("C*"))`.
  #
  # The test uses a cwd-relative path so that zr and the CRuby
  # reference resolve the same place. `/tmp/...` can land in different
  # directories on the two sides (see bundle_io_sys.rb).

  path = "spinel_file_class_test"

  File.binwrite(path, [72, 105, 33].pack("C*"))   # "Hi!"
  puts File.readable?(path)
  puts File.read(path)
  File.delete(path)
  puts File.exist?(path)
end

part "file directory predicates" do
  path = "spinel_file_predicate_test.txt"
  File.write(path, "x")

  puts File.directory?(".")
  puts File.directory?("./")
  puts File.directory?(path)
  puts File.file?(path)
  puts File.file?(".")
  puts File.directory?("spinel_missing_predicate_path")
  puts File.file?("spinel_missing_predicate_path")

  File.delete(path)
end

part "file read directory error" do
  begin
    File.read(".")
    puts "read succeeded"
  rescue => e
    puts e.class
    puts e.message.include?("Is a directory")
  end
end

part "file write binary string" do
  path = "spinel_file_write_binary_string.bin"

  payload = "A" + 0.chr + "B"

  File.write(path, payload)
  bytes = File.binread(path).bytes

  puts bytes.length
  if bytes.length == 3
    puts bytes[0]
    puts bytes[1]
    puts bytes[2]
  end
  puts payload.inspect.include?("B")

  File.delete(path) if File.exist?(path)
end

part "file write directory error" do
  begin
    File.write(".", "hello")
    puts "write succeeded"
  rescue => e
    puts e.class
    puts e.message.include?("Is a directory")
  end
end

part "fileio" do
  # Test basic File I/O.
  # Uses cwd-relative paths so the harness (which runs each test from
  # the project root) and the CRuby reference both write to the same
  # place on every platform — `/tmp/...` does not resolve the same
  # way on all platforms.

  # Write a file
  File.write("spinel_test.txt", "Hello from Spinel!\nLine 2\n")

  # Read the file
  content = File.read("spinel_test.txt")
  puts content

  # File.exist?
  puts File.exist?("spinel_test.txt")  # true
  puts File.exist?("spinel_nonexistent.txt")  # false

  # Clean up
  File.delete("spinel_test.txt")
  puts File.exist?("spinel_test.txt")  # false

  puts "done"
end

part "fileopen" do
  # Test File.open with block.
  # Uses a cwd-relative path for the same reason as test/fileio.rb.

  # Write with block
  File.open("spinel_fopen_test.txt", "w") do |f|
    f.puts "line 1"
    f.puts "line 2"
    f.puts "line 3"
  end

  # Read with block
  File.open("spinel_fopen_test.txt", "r") do |f|
    f.each_line do |line|
      puts line
    end
  end

  # File.open without block (returns file object)
  # Skip — needs explicit close, less common

  # Cleanup
  File.delete("spinel_fopen_test.txt")
  puts "done"
end

part "fileops" do
  puts File.join("home", "user")      # home/user
  puts File.basename("/path/to/file") # file
  puts "".empty?                      # true
  puts "hi".empty?                    # false
  puts 5.clamp(1, 10)                 # 5
  puts 15.clamp(1, 10)                # 10
  puts "hello".to_sym                 # hello
  puts "a".ord                        # 97
  puts "42".to_i + 1                  # 43
  puts "done"
end

part "io stat answers a file stat with the file s size" do
  p001 = "/tmp/sp_io_stat_repro.txt"
  File.write(p001, "hello world\n")
  File.open(p001) { |f| p f.stat.class }
  File.open(p001) { |f| p f.stat.size }
  File.open(p001) do |f|
    a001 = f.stat
    p a001.class
    p a001.size
  end
  File.delete(p001)
end

part "lstat reports the link itself where stat follows it" do
  p001 = "sp_issue_2986.tmp"
  File.write(p001, "xyz")
  s001 = File.lstat(p001)
  p s001.class
  p s001.size
  p s001.ftype
  File.symlink(p001, "sp_issue_2986.link") rescue nil
  l = File.lstat("sp_issue_2986.link")
  p l.ftype
  p File.stat("sp_issue_2986.link").ftype
  File.open(p001) { |f| p f.lstat.class }
  File.delete("sp_issue_2986.link")
  File.delete(p001)
end
