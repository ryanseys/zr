module Zr::Kern
  # `x * y + z` in ruby's C. A build of ruby for wasm32 has no instruction
  # that does both, so the product rounds before the sum does.
  #: (f64, f64, f64) -> f64
  def zr_arch_muladd(x, y, z)
    x * y + z
  end

  # A wasm module has nothing to ask.
  #: () -> void
  def zr_arch_start
  end
end
