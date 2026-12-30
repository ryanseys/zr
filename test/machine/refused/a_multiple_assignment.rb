# a multiple assignment takes as many locals as the def returns
module Zr::Kern
  #: (i32, ptr) -> i32
  def main(argc, argv)
    a, b = argc, argc
    a + b
  end
end
