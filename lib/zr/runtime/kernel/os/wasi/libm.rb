# WASI's libm is not linked in, so the WASI layer defines the three libm
# calls that the kernel makes: frexp and ldexp (Float#round, Float#floor
# and Math.frexp use them), and fmod, a port of musl 1.2.5's fmod.c
# (Copyright © 2005-2020 Rich Felker, et al., MIT; see
# THIRD_PARTY_NOTICES.md and licenses/musl.txt). All three are exact. The
# functions of Math are in math_*.rb, for every target.
#
# A uint64_t of musl is a ptr here (its `>>` and its comparisons are
# unsigned), and an operation that wraps in C uses Machine.uadd_wrap and
# the others.

module Zr::Kern
  # The fraction of `x` in [0.5, 1), with its power of two stored as an
  # I32 at `e`. Zero, an infinity and NaN return themselves with 0.
  #: (f64, ptr) -> f64
  def frexp(x, e)
    bits = Machine.ptr(Machine.bits(x))
    biased = Machine.word((bits >> 52) & 2047)
    shift = 0
    if biased == 0
      if x == Machine.f64(0)
        Machine.store32(e, 0, Machine.i32(0))
        return x
      end
      # A subnormal number: scale it by 2**54 into the normal range.
      bits = Machine.ptr(Machine.bits(x * Machine.f64(4850376798678024192)))
      biased = Machine.word((bits >> 52) & 2047)
      shift = 54
    end
    if biased == 2047
      Machine.store32(e, 0, Machine.i32(0))
      return x
    end
    Machine.store32(e, 0, Machine.i32(biased - 1022 - shift))
    Machine.f64(Machine.word((bits & Machine.word(0x800FFFFFFFFFFFFF)) | 0x3FE0000000000000))
  end

  # `x` times 2**`n`, rounded once, as musl's scalbn computes it: a scale
  # out of range is applied in at most three steps, each exact.
  #: (f64, i32) -> f64
  def ldexp(x, n)
    k = Machine.sword(n)
    y = x
    if k > 1023
      y = y * Machine.f64(9214364837600034816)
      k -= 1023
      if k > 1023
        y = y * Machine.f64(9214364837600034816)
        k -= 1023
        k = 1023 if k > 1023
      end
    elsif k < -1022
      # 2**-1022 * 2**53: the step keeps 53 bits, so a subnormal result
      # rounds only at the last multiply.
      y = y * Machine.f64(243194379878006784)
      k += 969
      if k < -1022
        y = y * Machine.f64(243194379878006784)
        k += 969
        k = -1022 if k < -1022
      end
    end
    y * Machine.f64(Machine.word(1023 + k) << 52)
  end

  # fmod(3): x - n*y for the integer n that truncates x/y, exact.
  #: (f64, f64) -> f64
  def fmod(x, y)
    uxi = Machine.ptr(Machine.bits(x))
    uyi = Machine.ptr(Machine.bits(y))
    ex = Machine.word((uxi >> 52) & 0x7FF)
    ey = Machine.word((uyi >> 52) & 0x7FF)
    sx = uxi >> 63
    if (uyi & 0x7FFFFFFFFFFFFFFF) == 0 || y != y || ex == 0x7FF
      return (x * y) / (x * y)
    end
    if (uxi & 0x7FFFFFFFFFFFFFFF) <= (uyi & 0x7FFFFFFFFFFFFFFF)
      return Machine.f64(0) * x if (uxi & 0x7FFFFFFFFFFFFFFF) == (uyi & 0x7FFFFFFFFFFFFFFF)

      return x
    end
    # Normalize x and y.
    if ex == 0
      i = Machine.ushl_wrap(uxi, 12)
      while (i >> 63) == 0
        ex -= 1
        i = Machine.ushl_wrap(i, 1)
      end
      uxi = Machine.ushl_wrap(uxi, Machine.ptr(1 - ex))
    else
      uxi &= 0x000FFFFFFFFFFFFF
      uxi |= Machine.ptr(1) << 52
    end
    if ey == 0
      i = Machine.ushl_wrap(uyi, 12)
      while (i >> 63) == 0
        ey -= 1
        i = Machine.ushl_wrap(i, 1)
      end
      uyi = Machine.ushl_wrap(uyi, Machine.ptr(1 - ey))
    else
      uyi &= 0x000FFFFFFFFFFFFF
      uyi |= Machine.ptr(1) << 52
    end
    # x mod y
    while ex > ey
      i = Machine.ptr(Machine.usub_wrap(uxi, uyi))
      if (i >> 63) == 0
        return Machine.f64(0) * x if i == 0

        uxi = i
      end
      uxi <<= 1
      ex -= 1
    end
    i = Machine.ptr(Machine.usub_wrap(uxi, uyi))
    if (i >> 63) == 0
      return Machine.f64(0) * x if i == 0

      uxi = i
    end
    while (uxi >> 52) == 0
      uxi <<= 1
      ex -= 1
    end
    # Scale the result.
    if ex > 0
      uxi -= Machine.ptr(1) << 52
      uxi |= Machine.ptr(ex) << 52
    else
      uxi >>= Machine.ptr(1 - ex)
    end
    Machine.f64(uxi | (sx << 63))
  end
end
