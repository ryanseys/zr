# The child of a spawn that forks tells its parent why it could not start.
# A signal that arrives while the parent waits for that must not hide it:
# `system` then gave false, as for a command that ran and failed.
File.write("no_interpreter", "#!/no/such/interpreter\n")
File.chmod(0o755, "no_interpreter")

count = 0
trap("USR1") { count += 1 }
parent = Process.pid
sender = spawn("while kill -USR1 #{parent} 2>/dev/null; do :; done")
p Array.new(150) { system("./no_interpreter", umask: 0o22) }.tally
Process.kill(:KILL, sender)
Process.wait(sender)
p count.positive?
# zr-test: needs processes
