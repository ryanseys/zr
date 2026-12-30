module Zr::Kern
  # `x * y + z` in ruby's C, which compilers for arm64 build as one
  # instruction that rounds once.
  #: (f64, f64, f64) -> f64
  def zr_arch_muladd(x, y, z)
    Libc.fma(x, y, z)
  end
end
