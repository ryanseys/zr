# A program starts with a standard stream closed, or open the wrong way,
# as a supervisor can leave them. A closed one gets the end of a pipe: it
# reads as empty, or a write fails with EPIPE, and no file that the
# program opens gets its number. No child starts while $stdout cannot
# take what waits for it.
script = <<~'RUBY'
  report = IO.for_fd(ARGV[0].to_i)
  def try = yield.inspect rescue $!.class.inspect
  report.puts "read #{try { $stdin.read }}, write #{try { $stdout.syswrite("x") }} and #{try { $stderr.syswrite("x") }}, " \
              "open #{File.open(IO::NULL).fileno > 2}, child #{try { print "p"; system("exit 3"); $?.exitstatus }}"
RUBY
usual = { in: IO::NULL, out: IO::NULL, err: IO::NULL }
[{}, { in: :close }, { out: :close }, { err: :close }, { in: :close, out: :close, err: :close },
 { in: [IO::NULL, "w"] }, { out: [IO::NULL, "r"], err: [IO::NULL, "r"] }].each do |streams|
  IO.pipe do |r, w|
    pid = spawn(RbConfig.ruby, "-e", script, w.fileno.to_s, w => w, **usual, **streams)
    w.close
    puts "#{streams}: #{r.read}"
    Process.wait(pid)
  end
end
# zr-test: needs processes
