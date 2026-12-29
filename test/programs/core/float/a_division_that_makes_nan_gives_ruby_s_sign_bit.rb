# ruby divides by a Float zero in code of its own, so the NaN of 0.0/0.0
# has a clear sign bit on each processor. x86's division sets the bit.
def bits(x) = [x].pack("G").unpack1("H*")

def quotients(x)
  y = x / x
  [y, -y, y + 1.0, 1.0 / -x, 0 / x, 1 / x, x / 0, x.quo(0), x.fdiv(0), 0.fdiv(0), x.send(:/, x), x.div(1.0)]
end
p quotients(0.0).map { |v| v.is_a?(Float) ? bits(v) : v }
p bits(0.0 / 0.0), bits(-0.0 / 0.0), bits(Float::NAN), bits(-Float::NAN)
p bits(1e-320 / 0.0), bits(-1.0 / 0.0), bits(1.5e300 / 1.0e-300), bits(1.5e-300 / 1.0e300)

# The same divisions when only one side is known to be a Float.
def mixed(a, b) = a / b
p [[0, 0.0], [0.0, 0], [-0.0, 0], [3, -0.0], [0.0, 0.0], [7, 2.0], [7.0, 2]].map { |a, b| bits(mixed(a, b)) }
