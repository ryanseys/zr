# a multiple assignment is `low, high = Machine.umul_add(x, y, a, b)` in the kernel subset
module Zr::Kern
  #: (i32, ptr) -> i32
  def main(argc, argv)
    a, b = argc, argc
    a + b
  end
end
