# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "file expand path" do
  # File.expand_path: pure-string absolute-path expansion. Only absolute
  # bases/paths are exercised so the result is independent of cwd/HOME.
  puts File.expand_path("test", "/tmp")
  puts File.expand_path("/a/b/c")
  puts File.expand_path("../x", "/a/b")
  puts File.expand_path("./y", "/a/b")
  puts File.expand_path("a/../b/./c", "/root")
  puts File.expand_path("", "/tmp")
  puts File.expand_path("/")
  puts File.expand_path("p/q/../../r", "/base")
end

part "file join collapses separators" do
  # `File.join` collapses a separator at the seam rather than doubling it, and
  # flattens a nested Array argument.

  puts File.join("a", "b", "c")
  puts File.join("a/", "b")
  puts File.join("a", "/b")
  puts File.join("a/", "/b")
  puts File.join("/a", "b")
  puts File.join("a", ["b", "c"])
  p File.absolute_path?("/abs")
  p File.absolute_path?("rel")
end

part "file pure path family" do
  # `File`'s pure-path family: string work that never touches the disk. Every
  # expectation oracle-read from ruby -- including the two that read
  # like off-by-ones (a TRAILING dot IS an extension, a LEADING one is not).

  puts File.basename("/home/user/notes.md")
  puts File.basename("/home/user/notes.md", ".md")
  puts File.basename("/home/user/notes.md", ".*")
  puts File.basename("/a/b/")
  puts File.basename("/")
  puts File.dirname("/home/user/notes.md")
  puts File.dirname("solo")
  puts File.dirname("/x")
  p File.extname("archive.tar.gz")
  p File.extname(".bashrc")
  p File.extname("trailing.")
  p File.extname("plain")
  p File.split("/a/b/c.rb")
end

part "file unlink rename" do
  filename = "test_unlink_rename_temp.txt"
  renamed = "test_unlink_rename_temp2.txt"
  File.write(filename, "file op test")
  File.rename(filename, renamed)
  puts File.exist?(filename)
  puts File.exist?(renamed)
  File.unlink(renamed)
  puts File.exist?(renamed)
end

part "io buffer new answers its size and prints no experimental" do
  b = IO::Buffer.new(8)
  p b.size
end

part "next value select" do
  # `next <cond>` inside a select/reject block decides the element's inclusion,
  # instead of being dropped as a bare skip.
  p [1, 2, 3, 4].select { |x| next true if x == 2; x > 2 }          # [2, 3, 4]
  p [1, 2, 3, 4].reject { |x| next true if x == 1; x.even? }        # [3]
  p [1, 2, 3].select { |x| next false if x == 2; true }             # [1, 3]
  p ["a", "bb", "ccc"].select { |s| next false if s == "bb"; s.length >= 1 } # ["a", "ccc"]

  # An int- or float-valued block is truthy unless it is nil -- 0 / 0.0 select.
  p [1, 2, 3, 4].select { |x| x % 2 }                               # [1, 2, 3, 4]
  p [1, 2, 3, 4].reject { |x| x % 2 }                               # []
  p [1, 2, 3].select { |x| next 0 if x == 2; x }                    # [1, 2, 3]
  p [1, 2, 3, 4].select { |x| (x % 2).to_f }                        # [1, 2, 3, 4]

  # Plain select/reject (no next) keep their behavior.
  p [1, 2, 3, 4].select { |x| x > 2 }                               # [3, 4]
  p [1, 2, 3, 4].reject(&:even?)                                     # [1, 3]
end

part "puts nil" do
  # `puts nil` (a nil literal) and `puts nil.itself` print a single empty
  # line, not `0`. (A nil-*typed* method/ivar that carries a real value is
  # deliberately left on the value path, so this gates on the syntactic
  # form, not the inferred type.)
  puts nil
  puts nil.itself
  puts "end"
end

part "reading a write only handle raises ioerror before the" do
  # Reading a write-only IO (or writing a read-only one) is an IOError ("not
  # opened for reading"/"not opened for writing") -- ruby checks the mode
  # before touching the fd. zr lets the syscall fail and raises
  # Errno::EBADF. (Found by the 2026-08-24 probe sweep.)
  begin
    File.open("/dev/null", "w") { |f| f.read }
  rescue IOError => e
    puts "#{e.class}: #{e.message}"
  end
  begin
    File.open("/dev/null", "r") { |f| f.write("x") }
  rescue IOError => e
    puts "#{e.class}: #{e.message}"
  end
end

part "stdout answers tty chains and reports its fileno" do
  # IO#tty?/#isatty, IO#<< (chainable), and IO#fileno on STDOUT/STDERR. Many gems
  # call these on STDOUT/STDERR, which are concrete IO objects. The test harness
  # redirects stdout/stderr, so tty? is false.
  puts STDOUT.tty?
  puts STDERR.isatty
  STDOUT << "a" << "b" << "c\n"
  puts STDOUT.fileno
  puts STDERR.fileno
end
