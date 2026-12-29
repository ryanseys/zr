

b = Ruby::Box.new
b.eval("$boxg = 7")
p $boxg
p b.eval("$boxg")
# zr-test: env RUBY_BOX=1 RUBYOPT=-W:no-experimental
