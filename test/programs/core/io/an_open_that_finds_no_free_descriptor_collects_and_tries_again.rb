# An open, a glob or a Dir.new that finds no free descriptor (EMFILE)
# collects, which closes the Files that the program dropped, and tries
# once more, as rb_gc_for_fd does (test_dir.rb's test_glob_gc_for_fd). So
# does all else that makes a descriptor.
# An eval needs no descriptor, also when it is the program's first.
require "socket"
require "tmpdir"
Dir.mktmpdir do |root|
  ("a".."e").each { |name| File.write(File.join(root, name), "") }
  Process.setrlimit(Process::RLIMIT_NOFILE, 50)
  begin
    fs = []
    tap { tap { tap { (0..100).each { fs << File.open(IO::NULL) } } } }
  rescue Errno::EMFILE => e
    p e.class, eval("fs.size > 30")
  ensure
    fs.clear
  end
  p Dir.glob("*", base: root).sort
  p File.open(IO::NULL).closed?, Dir.new(root).children.sort.size
  [-> { Dir.new(root) }, -> { IO.pipe }, -> { $stdin.dup }, -> { IO.popen("cat", "r+") },
   -> { UNIXSocket.pair }, -> { Socket.new(:INET, :DGRAM) }].each { |make| p 60.times { make.call } }
  # These keep no descriptor and need one for a moment.
  [-> { Dir.children(root).size }, -> { Dir.empty?(root) }, -> { system("exit 7", umask: 0o77) }].each do |use|
    p 60.times.map { $stdin.dup && use.call }.uniq
  end
end
# zr-test: needs rlimits
