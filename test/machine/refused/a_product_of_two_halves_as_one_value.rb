# Machine.umul_add gives two halves: write `low, high = Machine.umul_add(x, y, a, b)`
module Zr::Kern
  #: (i32, ptr) -> i32
  def main(argc, argv)
    Machine.i32(Machine.umul_add(argv, argv, argv, argv))
  end
end
