# `low, high = Machine.umul_add(x, y, a, b)`: products of 128 bits, sums
# with a carry, and a difference with a borrow, over the limbs of two
# numbers in memory. It writes each result in hex, the high limb first.
module Zr::Kern
  module Libc
    #: (i32, ptr, word) -> word
    def self.write(fd, buf, count) = Machine.import
  end

  LIMBS = 3

  #: (ptr) -> void
  def put_hex(n)
    buf = Machine.slot(16)
    at = 16
    while at > 0
      at -= 1
      digit = Machine.word(n & 15)
      n >>= 4
      Machine.store8(buf + at, 0, Machine.i8(digit < 10 ? 48 + digit : 87 + digit))
    end
    Libc.write(1, buf, 16)
  end

  #: (ptr, word) -> void
  def put_limbs(p, n)
    while n > 0
      n -= 1
      put_hex(Machine.ptr(Machine.load64(p + (n * 8), 0)))
    end
    line = Machine.slot(1)
    Machine.store8(line, 0, Machine.i8(10))
    Libc.write(1, line, 1)
  end

  #: (ptr, word) -> ptr
  def limb(p, i)
    Machine.ptr(Machine.load64(p + (i * 8), 0))
  end

  # The product of two numbers of LIMBS limbs.
  #: (ptr, ptr, ptr) -> void
  def times(out, a, b)
    i = 0
    while i < LIMBS * 2
      Machine.store64(out + (i * 8), 0, 0)
      i += 1
    end
    i = 0
    while i < LIMBS
      carry = Machine.ptr(0)
      j = 0
      while j < LIMBS
        low, carry = Machine.umul_add(limb(a, i), limb(b, j), limb(out, i + j), carry)
        Machine.store64(out + ((i + j) * 8), 0, Machine.word(low))
        j += 1
      end
      Machine.store64(out + ((i + LIMBS) * 8), 0, Machine.word(carry))
      i += 1
    end
  end

  # The sum of two numbers of LIMBS limbs, and its carry as one limb more.
  #: (ptr, ptr, ptr) -> void
  def plus(out, a, b)
    carry = Machine.ptr(0)
    i = 0
    while i < LIMBS
      sum, carry = Machine.umul_add(limb(a, i), 1, limb(b, i), carry)
      Machine.store64(out + (i * 8), 0, Machine.word(sum))
      i += 1
    end
    Machine.store64(out + (LIMBS * 8), 0, Machine.word(carry))
  end

  # The difference: `a + ~b + 1`, with the borrow as a carry that is not
  # there.
  #: (ptr, ptr, ptr) -> void
  def minus(out, a, b)
    carry = Machine.ptr(1)
    i = 0
    while i < LIMBS
      left, carry = Machine.umul_add(limb(a, i), 1, limb(b, i) ^ Machine.ptr(-1), carry)
      Machine.store64(out + (i * 8), 0, Machine.word(left))
      i += 1
    end
    Machine.store64(out + (LIMBS * 8), 0, Machine.word(carry))
  end

  #: (i32, ptr) -> i32
  def main(argc, argv)
    a = Machine.slot(24)
    b = Machine.slot(24)
    out = Machine.slot(48)
    Machine.store64(a, 0, -1)
    Machine.store64(a, 8, -1)
    Machine.store64(a, 16, 0x7123_4567_89ab_cdef)
    Machine.store64(b, 0, -1)
    Machine.store64(b, 8, 0)
    Machine.store64(b, 16, -1)
    times(out, a, b)
    put_limbs(out, 6)
    times(out, a, a)
    put_limbs(out, 6)
    plus(out, a, b)
    put_limbs(out, 4)
    minus(out, a, b)
    put_limbs(out, 4)
    minus(out, b, a)
    put_limbs(out, 4)
    put_limbs(b, 3)
    Machine.i32(0)
  end
end
