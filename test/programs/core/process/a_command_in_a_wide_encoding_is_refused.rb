def try = (p yield) rescue puts("#{$!.class}: #{$!.message}")
wide = "true".encode("UTF-16LE")
try { system(wide) }
try { system("true", wide) }
try { spawn({ "A" => wide }, "true") }
try { IO.popen(["true", wide]) }
try { system("true\0") }
# zr-test: needs processes
