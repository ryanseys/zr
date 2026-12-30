# F64 in the kernel subset: arithmetic, comparison, the conversions,
# literals, a table and a def that returns two values, printed as integers.
module Zr::Kern
  module Libc
    #: (i32, ptr, word) -> word
    def self.write(i, p, n) = Machine.import
    #: (i32) -> void
    def self.exit(i) = Machine.import
  end

  #: (word) -> void
  def put_word(n)
    buf = Machine.slot(24)
    at = 23
    Machine.store8(buf + at, 0, Machine.i8(10))
    if n == 0
      at = at - 1
      Machine.store8(buf + at, 0, Machine.i8(48))
    end
    neg = n < 0
    if neg
      n = 0 - n
    end
    while n > 0
      at = at - 1
      Machine.store8(buf + at, 0, Machine.i8(48 + (n % 10)))
      n = n / 10
    end
    if neg
      at = at - 1
      Machine.store8(buf + at, 0, Machine.i8(45))
    end
    Libc.write(1, buf + at, 24 - at)
  end

  #: (f64, f64) -> f64
  def average(a, b)
    (a + b) / Machine.to_f64(2)
  end

  #: (bool) -> word
  def flag(b)
    b ? 1 : 0
  end

  # The sum and what its rounding lost: two values.
  #: (f64, f64) -> [f64, f64]
  def exact_sum(a, b)
    sum = a + b
    [sum, b - (sum - a)]
  end

  #: (i32, ptr) -> i32
  def main(argc, argv)
    one_and_half = Machine.f64(4609434218613702656)
    x = (one_and_half + Machine.f64(4612248968380809216)) * Machine.to_f64(2)
    put_word(Machine.to_int(x * Machine.to_f64(100)))
    put_word(Machine.to_int(Machine.floor(Machine.to_f64(0) - one_and_half)))
    put_word(Machine.to_int(Machine.ceil(one_and_half)))
    put_word(Machine.to_int(Machine.nearest(Machine.f64(4612248968380809216))))
    put_word(Machine.to_int(Machine.sqrt(Machine.to_f64(144))))
    put_word(Machine.to_int(Machine.fabs(-x)))
    put_word(Machine.bits(Machine.to_f64(1)))
    put_word(Machine.to_int(average(Machine.to_f64(3), Machine.to_f64(4)) * Machine.to_f64(10)))
    nan = Machine.f64(9221120237041090560)
    put_word(flag(nan == nan) + (flag(nan != nan) * 10) + (flag(one_and_half < x) * 100) + (flag(x <= one_and_half) * 1000) + (flag(nan < x) * 10000))
    put_word(Machine.to_int(Machine.trunc(Machine.to_f64(0) - Machine.f64(4612248968380809216))))
    sum, lost = exact_sum(9007199254740992.0, 1.5)
    put_word(Machine.to_int(sum) - 9007199254740992)
    put_word(Machine.to_int(lost * 2.0))
    table = Machine.table(0.25, -1.5e3, 7)
    put_word(Machine.to_int((Machine.f64(Machine.load64(table, 0)) * 8.0) + Machine.f64(Machine.load64(table, 8))) + Machine.load64(table, 16))
    Libc.exit(0)
    0
  end
end
