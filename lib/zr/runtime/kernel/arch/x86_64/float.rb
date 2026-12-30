module Zr::Kern
  # `x * y + z` in ruby's C. A build of ruby for x86_64 has no instruction
  # that does both, so the product rounds before the sum does.
  #: (f64, f64, f64) -> f64
  def zr_arch_muladd(x, y, z)
    x * y + z
  end

  # What the runtime learns of the processor at its start: each function
  # with a `Machine.fma` reads `fma`, and goes on in its version without
  # the instruction while the static is 0.
  #: () -> void
  def zr_arch_start
    Machine.store64(Machine.static(:fma, 8), 0, zr_x86_fma())
  end
end
