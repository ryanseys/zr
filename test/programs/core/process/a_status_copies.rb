status = (system("exit 3"); $?)
copy = status.dup
p copy.exitstatus, copy == status, copy.pid == status.pid, status.clone.success?
# zr-test: needs processes
