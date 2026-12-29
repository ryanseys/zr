

b = Ruby::Box.new
p b.eval("__FILE__")
begin
  b.eval("raise 'x'")
rescue RuntimeError => e
  p e.backtrace.first(2)
end
# zr-test: env RUBY_BOX=1 RUBYOPT=-W:no-experimental
