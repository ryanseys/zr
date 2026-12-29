# The same isolation through a `class << self` body rather than a
# `def self.x`, which reaches the class-method channel by another route.



b = Ruby::Box.new
b.eval("class Hash; class << self; def qq = 1; end; end")
p Hash.respond_to?(:qq)
p b.eval("Hash.qq")
# zr-test: env RUBY_BOX=1 RUBYOPT=-W:no-experimental
