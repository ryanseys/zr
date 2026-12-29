# Interrupt, unlike the other signals, is reported before the process
# ends by SIGINT.
at_exit { puts :handler }
raise Interrupt

# zr-test: signal 2
# zr-test: needs processes
