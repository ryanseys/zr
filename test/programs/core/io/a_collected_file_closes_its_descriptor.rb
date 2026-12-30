# The collector closes the descriptors of a File, a Dir or a duplex popen
# that it frees, as CRuby's fptr_finalize and dir_free do. A File that the
# program closed, or that gave up its descriptor, closes nothing: by then
# the number may belong to another file. Nor does an open or a popen that
# its options stop leave one open. At the end of the program the
# descriptors stay open for the program's own finalizers.
require "tmpdir"

def fds = Dir.children("/dev/fd").size
def open_some
  20.times do
    File.open(IO::NULL)
    Dir.new("/")
    File.open(IO::NULL, "w", newline: :bogus) rescue 0
    IO.popen("true", external_encoding: "bogus") rescue 0
    IO.popen("true", bogus: 1) rescue 0
  end
  3.times { IO.popen("cat", "r+") }
end
before = fds
open_some
GC.start
p fds <= before

def closed_then_reused
  a = File.open(IO::NULL)
  a.close
  File.open(IO::NULL)
end
kept = closed_then_reused
GC.start
p kept.closed?, kept.stat.chardev?

def half_closed = 3.times { IO.popen("cat >/dev/null", "r+").close_read }
half_closed
kept = Array.new(5) { File.open(IO::NULL) }
GC.start
p kept.all? { |file| file.stat.chardev? }

# A copy has a descriptor of its own, and only that one closes with it.
def copied(file) = [file.dup, file.clone].size
file = File.open(IO::NULL)
p copied(file)
GC.start
p file.stat.chardev?

def given_up
  f = File.open(IO::NULL)
  f.autoclose = false
  f.fileno
end
fd = given_up
GC.start
p IO.for_fd(fd, autoclose: false).closed?

p File.open(IO::NULL).instance_variables.include?(:@closer)

log = File.open(File.join(Dir.tmpdir, "zr-fd-#{Process.pid}"), "w")
ObjectSpace.define_finalizer(Object.new, proc { log.puts "written at exit"; log.flush; puts File.read(log.path); File.delete(log.path) })
# zr-test: needs macos linux
