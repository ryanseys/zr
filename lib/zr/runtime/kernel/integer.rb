module Zr::Kern
  # Integer's builtins. Two fixnums are done here, and any other two
  # Integers in bignum.rb.
  # Compiled code inlines the fixnum fast path of each operator below while
  # its gate bit is clear. A redefinition sets the bit (see
  # zr_define_method), and then every site makes the call. The gate word is
  # in its own register. `Machine.gates` reads it, `Machine.gates_set`
  # writes it and its static, and `Machine.gates_enter` loads it from the
  # static where foreign code enters.
  GATE_PLUS = 1
  GATE_MINUS = 2
  GATE_MUL = 4
  GATE_DIV = 8
  GATE_MOD = 16
  GATE_LT = 32
  GATE_LE = 64
  GATE_GT = 128
  GATE_GE = 256
  GATE_EQ = 512
  GATE_NE = 1024
  GATE_NOT = 2048
  GATE_AREF = 4096
  GATE_ASET = 8192
  GATE_AND = 65536
  GATE_OR = 131072
  GATE_XOR = 262144
  GATE_SHR = 524288
  GATE_HASH_AREF = 1048576
  GATE_HASH_ASET = 2097152
  # The named calls that have their own fast path (zr_opt_getbyte and the
  # others). Their bits are above the operator bits, in the same word.
  GATE_GETBYTE = 1 << 31
  GATE_SETBYTE = 1 << 32
  GATE_SUCC = 1 << 33
  GATE_PUSH = 1 << 34
  GATE_POP = 1 << 35
  GATE_SHIFT = 1 << 36
  GATE_EMPTY_P = 1 << 37
  # Proc#call, #[], #yield and #=== on a `&b` parameter that is bound to
  # the block that the caller gave (zr_opt_block_call).
  GATE_PROC_CALL = 1 << 38
  # `is_a?`, `kind_of?` and `instance_of?` from Kernel, for every object.
  # These two gates close when any class defines a method of that name,
  # because a site gets the result from the receiver's class only.
  GATE_IS_A = 1 << 39
  GATE_INSTANCE_OF = 1 << 40
  # Symbol#===: a `case` whose `when` values are all symbol literals
  # compares the subject with each symbol by identity
  # (Function::Control#symbol_case). A `case` arm on a class does not use
  # a gate for Module#===. Its cache entry records whether `===` is
  # Module's. A gate cannot see SystemCallError's own `===`, because the
  # core defines it before the program starts.
  GATE_SYM_EQQ = 1 << 41
  # `nil?` from Kernel and NilClass. The gate closes when any class
  # defines a method of that name, because a site gets the result from
  # the receiver only.
  GATE_NIL_P = 1 << 42
  # Array#each, Integer#times and Range#each. A site with a block literal
  # runs the loop inline while each method is the original of its class
  # (Function::Iterators).
  GATE_EACH = 1 << 43
  GATE_TIMES = 1 << 44
  GATE_RANGE_EACH = 1 << 45
  # Integer#-@ and Float#-@: a site negates a fixnum or a flonum inline.
  GATE_UMINUS = 1 << 46
  GATE_FLO_UMINUS = 1 << 47
  # Integer#<=>: the core library compares two fixnums natively while it
  # is ruby's own, as CRuby's OPTIMIZED_CMP does.
  GATE_CMP = 1 << 48
  # Array#map and Array#select: a site with a block literal runs the
  # loop inline, and pushes to the new Array there (Function::Iterators).
  GATE_MAP = 1 << 49
  GATE_SELECT = 1 << 50
  # Integer#upto from one fixnum to another: Ruby's C counts in a loop
  # with no send, so the site does too.
  GATE_UPTO = 1 << 51
  # Math's functions: a site `Math.f(x)` calls C's for a Float or an Integer
  # directly, with no send and no Float object, while Math's singleton
  # methods are the core's (zr_math_gate_rows).
  GATE_MATH = 1 << 52
  # Closes when the first ractor task starts (zr_ractor_enter_m). Until
  # then, an inline instance variable read or write needs no test of the
  # task: no task can be a ractor's. After, every one goes to the kernel,
  # which applies the ractor rule for the task that runs.
  GATE_RACTOR = 1 << 53
  # Integer#to_f: Math converts a fixnum natively while it is ruby's own,
  # and sends a program's to_f once one replaces it (rb_to_float).
  GATE_INT_TO_F = 1 << 54
  # String#== and Symbol#==, and `<=>` of String and Float: a walk over an
  # Array compares its elements natively while they are ruby's own
  # (array_walk.rb).
  GATE_STR_EQ = 1 << 56
  GATE_SYM_EQ = 1 << 57
  GATE_STR_CMP = 1 << 58
  GATE_FLO_CMP = 1 << 59
  # Hash#default: a lookup that finds no key reads the default from the Hash
  # while it is ruby's own (zr_hash_missing).
  GATE_HASH_DEFAULT = 1 << 60
  # Array#max, #min, #hash and #include?, which `[a, b].max` and the like do
  # with no Array and no send (Lower::Function::Sends#literal_send).
  GATE_LITERAL_SEND = 1 << 61

  # Writes the decimal digits of `n` into `buf` and returns the number of
  # bytes. `buf` must have 24 bytes.
  #: (word, ptr) -> word
  def zr_long_digits(n, buf)
    w = zr_word_size(n)
    count = zr_decimal_count(w)
    if n < 0
      Machine.store8(buf, 0, Machine.i8(45))
      zr_decimal_write(buf + 1 + count, w, count)
      return count + 1
    end
    zr_decimal_write(buf + count, w, count)
    count
  end

  # The count of the decimal digits of `w`: one, for zero.
  #: (ptr) -> word
  def zr_decimal_count(w)
    count = 1
    while w >= 10000
      _, q = Machine.umul_add(w, 0x346DC5D63886594B, 0, 0)
      w = q >> 11
      count += 4
    end
    if w >= 1000
      return count + 3
    end
    w >= 100 ? count + 2 : (w >= 10 ? count + 1 : count)
  end

  # `Integer#to_s(base = 10)`: digits in any base from 2 to 36.
  #: (value, value) -> value
  def zr_int_to_s(v, base)
    if base == zr_fix(10)
      return zr_int_text(v, 10)
    end
    # As NUM2INT: nil is not a radix, and a Float truncates to an Integer.
    out = Machine.slot(8)
    r = zr_index_operand(base, out)
    return r if r == QUNDEF
    radix = Machine.load64(out, 0)
    if radix < 2 || radix > 36
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("invalid radix "), 14)
      zr_buf_long(b, radix)
      return zr_raise_buf(zr_global(G_ARGUMENT_ERROR), b)
    end
    zr_int_text(v, radix)
  end

  # rb_int2str: the digits of the Integer `v` in `base`, from 2 to 36.
  #: (value, word) -> value
  def zr_int_text(v, base)
    if !zr_fixnum_p(v)
      return zr_big_to_s(v, base)
    end
    buf = Machine.slot(72)
    if base == 10
      return zr_usascii_str_new(buf, zr_long_digits(zr_fix2long(v), buf))
    end
    digits = Machine.bytes("0123456789abcdefghijklmnopqrstuvwxyz")
    w = zr_word_size(zr_fix2long(v))
    at = 72
    while at == 72 || w != 0
      q = w / base
      at -= 1
      Machine.store8(buf + at, 0, Machine.load8(digits + (w - (q * base)), 0))
      w = q
    end
    if zr_fix2long(v) < 0
      at -= 1
      Machine.store8(buf + at, 0, Machine.i8(45))
    end
    zr_usascii_str_new(buf + at, 72 - at)
  end

  # The same for the core library, which asks no `to_s` of the program.
  #: (value, value) -> value
  def zr_int_text_m(v, base)
    zr_int_text(v, zr_fix2long(base))
  end

  #: (value) -> value
  def zr_fixnum_p_m(v)
    zr_bool(zr_fixnum_p(v))
  end

  # CRuby's rb_num_coerce_bin / relop / cmp. `other.coerce(recv)` returns
  # [a, b], and the operator runs as `a mid b`. If `other` has no coerce,
  # `kind` decides: 0 and 3 raise the TypeError, 1 raises the comparison
  # failure (rb_num_coerce_relop), and 2 returns nil.
  #: (value, value, word, word) -> value
  def zr_num_coerce(recv, other, mid, kind)
    if kind != 3 && !zr_special_p(other)
      slot = Machine.slot(8)
      # do_coerce: rb_check_funcall finds a private coerce too.
      responds = zr_check_funcall(other, Machine.id(:coerce))
      return responds if responds == QUNDEF
      if responds == QTRUE
        Machine.store64(slot, 0, Machine.word(recv))
        pair = zr_send(other, Machine.id(:coerce), 1, slot)
        return pair if pair == QUNDEF
        bad = !zr_cell_p(pair, T_ARRAY) || RArray[pair].len != 2
        # do_coerce with err false: a comparison treats a nil from coerce
        # as no coerce at all; any other result that is no pair raises.
        if bad && !(pair == QNIL && (kind == 1 || kind == 2))
          return zr_raise_msg(zr_global(G_TYPE_ERROR), Machine.bytes("coerce must return [x, y]"), 25)
        end
        if !bad
          first = zr_ary_at(pair, 0)
          second = zr_ary_at(pair, 1)
          # A bit operator (`kind` 4) runs only when the first of the pair
          # has it, as num_funcall_bit_1's rb_check_funcall finds it. If
          # not, it fails as the operand fails.
          answers = kind == 4 ? zr_check_funcall(first, mid) : Machine.value(QTRUE)
          return answers if answers == QUNDEF
          if answers == QTRUE
            Machine.store64(slot, 0, Machine.word(second))
            r = zr_send(first, mid, 1, slot)
            # ensure_cmp: a comparison whose answer is nil fails.
            if kind == 1 && r == QNIL
              return zr_cmperr(recv, other)
            end
            return r
          end
        end
      end
    end
    if kind == 2
      return Machine.value(QNIL)
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    if kind == 1
      zr_buf_push(b, Machine.bytes("comparison of "), 14)
      zr_buf_class_of(b, recv)
      zr_buf_push(b, Machine.bytes(" with "), 6)
    end
    # The message shows a Float (heap or not) with inspect, as CRuby's
    # coerce_failed and rb_cmperr do. It shows any other value by its class.
    if zr_special_p(other) || zr_float_p(other)
      s = zr_inspect(other)
      return s if s == QUNDEF
      zr_buf_str(b, s)
    else
      # rb_obj_class written with PRIsVALUE: the class's own to_s.
      s = zr_send(zr_real_class(other), Machine.id(:to_s), 0, 0)
      return s if s == QUNDEF
      if zr_cell_p(s, T_STRING)
        zr_buf_str(b, s)
      else
        zr_buf_class_of(b, other)
      end
    end
    if kind == 1
      zr_buf_push(b, Machine.bytes(" failed: coercion was not possible"), 34)
      return zr_raise_buf(zr_global(G_ARGUMENT_ERROR), b)
    end
    zr_buf_push(b, Machine.bytes(" can't be coerced into "), 23)
    zr_buf_class_of(b, recv)
    zr_raise_buf(zr_global(G_TYPE_ERROR), b)
  end

  # `zr_num_coerce` for the core. The operator is a Symbol and the kind is
  # an Integer.
  #: (value, value, value, value) -> value
  def zr_num_coerce_m(recv, other, mid, kind)
    zr_num_coerce(recv, other, zr_sym2id(mid), zr_fix2long(kind))
  end

  # The operators. The operand of each one is an Integer, a Float, or a
  # value that the coerce protocol takes (zr_num_coerce).

  #: (value, word, ptr, value, value) -> value
  def zr_int_plus(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if zr_fixnum_p(recv) && zr_fixnum_p(other)
      return zr_int_from_word(zr_fix2long(recv) + zr_fix2long(other))
    end
    if zr_float_p(other)
      return zr_float_new(zr_int_double(recv) + zr_float_value(other))
    end
    if zr_integer_p(other)
      return zr_big_add(recv, other)
    end
    zr_int_coerce(recv, other, Machine.id(:+))
  end

  # The sum or the product of an Integer and an operand that is no Integer
  # or Float. fix_plus and fix_mul leave a Complex to its own operator.
  #: (value, value, word) -> value
  def zr_int_coerce(recv, other, mid)
    if zr_fixnum_p(recv) && zr_cell_p(other, T_COMPLEX)
      args = Machine.roots(1)
      Machine.store64(args, 0, Machine.word(recv))
      return zr_core_send(other, mid, 1, args)
    end
    zr_num_coerce(recv, other, mid, 0)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_int_minus(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if zr_fixnum_p(recv) && zr_fixnum_p(other)
      return zr_int_from_word(zr_fix2long(recv) - zr_fix2long(other))
    end
    if zr_float_p(other)
      return zr_float_new(zr_int_double(recv) - zr_float_value(other))
    end
    if zr_integer_p(other)
      return zr_big_sub(recv, other)
    end
    zr_num_coerce(recv, other, Machine.id(:-), 0)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_int_mul(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if zr_float_p(other)
      return zr_float_new(zr_int_double(recv) * zr_float_value(other))
    end
    if zr_integer_p(other)
      return zr_big_mul(recv, other)
    end
    zr_int_coerce(recv, other, Machine.id(:*))
  end

  # Floored division and modulo, as Ruby defines them. The caller must
  # make sure that the divisor is not zero.
  #: (word, word) -> word
  def zr_floor_div(a, b)
    q = Machine.sdiv(a, b)
    if (Machine.srem(a, b) != 0) && ((a < 0) != (b < 0))
      q -= 1
    end
    q
  end

  #: (word, word) -> word
  def zr_floor_mod(a, b)
    a - (zr_floor_div(a, b) * b)
  end

  #: () -> value
  def zr_divided_by_zero
    zr_raise_msg(zr_global(G_ZERO_DIVISION_ERROR), Machine.bytes("divided by 0"), 12)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_int_div(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if other == zr_fix(0)
      return zr_divided_by_zero()
    end
    if zr_fixnum_p(recv) && zr_fixnum_p(other)
      return zr_int_from_word(zr_floor_div(zr_fix2long(recv), zr_fix2long(other)))
    end
    if zr_float_p(other)
      return zr_float_new(zr_int_double(recv) / zr_float_value(other))
    end
    if zr_integer_p(other)
      return zr_big_divide(recv, other, BIG_QUOTIENT)
    end
    zr_num_coerce(recv, other, Machine.id(:/), 0)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_int_mod(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if other == zr_fix(0)
      return zr_divided_by_zero()
    end
    if zr_fixnum_p(recv) && zr_fixnum_p(other)
      return zr_fix(zr_floor_mod(zr_fix2long(recv), zr_fix2long(other)))
    end
    if zr_float_p(other)
      if !zr_fixnum_p(recv)
        # rb_big_modulo: a Float divisor goes to Float#% as rb_funcall sends
        # it, so its frame shows under this one.
        f = zr_core_send(recv, Machine.id(:to_f), 0, 0)
        return f if f == QUNDEF
        return zr_core_send(f, Machine.id(:%), 1, argv)
      end
      y = zr_float_value(other)
      if y == Machine.f64(0)
        return zr_divided_by_zero()
      end
      return zr_float_new(zr_float_mod(Machine.to_f64(zr_fix2long(recv)), y))
    end
    if zr_integer_p(other)
      return zr_big_divide(recv, other, BIG_MODULO)
    end
    zr_num_coerce(recv, other, Machine.id(:%), 0)
  end

  # The bit operators.
  #: (value, word, ptr, value, value) -> value
  def zr_int_and(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if zr_fixnum_p(recv) && zr_fixnum_p(other)
      return zr_fix(zr_fix2long(recv) & zr_fix2long(other))
    end
    if zr_integer_p(other)
      return zr_big_bitwise(recv, other, BIG_AND)
    end
    zr_num_coerce(recv, other, Machine.id(:&), 4)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_int_or(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if zr_fixnum_p(recv) && zr_fixnum_p(other)
      return zr_fix(zr_fix2long(recv) | zr_fix2long(other))
    end
    if zr_integer_p(other)
      return zr_big_bitwise(recv, other, BIG_OR)
    end
    zr_num_coerce(recv, other, Machine.id(:|), 4)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_int_xor(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if zr_fixnum_p(recv) && zr_fixnum_p(other)
      return zr_fix(zr_fix2long(recv) ^ zr_fix2long(other))
    end
    if zr_integer_p(other)
      return zr_big_bitwise(recv, other, BIG_XOR)
    end
    zr_num_coerce(recv, other, Machine.id(:^), 4)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_int_not(recv, argc, argv, cref, blk)
    if !zr_fixnum_p(recv)
      return zr_big_complement(recv)
    end
    zr_fix(0 - zr_fix2long(recv) - 1)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_int_lshift(recv, argc, argv, cref, blk)
    zr_int_shift(recv, Machine.value(Machine.load64(argv, 0)), true)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_int_rshift(recv, argc, argv, cref, blk)
    zr_int_shift(recv, Machine.value(Machine.load64(argv, 0)), false)
  end

  # `x << count`, or `x >> count` when not `left`.
  #: (value, value, bool) -> value
  def zr_int_shift(x, count, left)
    if !zr_integer_p(count)
      count = zr_shift_count(count)
      return count if count == QUNDEF
    end
    if zr_fixnum_p(x) && zr_fixnum_p(count)
      a = zr_fix2long(x)
      n = left ? zr_fix2long(count) : 0 - zr_fix2long(count)
      if n <= 0
        # The hardware uses the shift count mod 64, but ruby shifts all bits
        # out.
        return zr_fix(n <= -63 ? (a < 0 ? -1 : 0) : a >> (0 - n))
      end
      # `a << n` fits in a word when the bits that it shifts out, and the
      # new sign bit, are all copies of the sign: all 0 or all 1.
      top = n < 62 ? a >> (63 - n) : 1
      if top == 0 || top == -1
        return zr_int_from_word(a << n)
      end
    end
    zr_big_shift(x, count, left)
  end

  # The shift count of an operand that is no Integer: its to_int, as
  # rb_to_int calls it (a Float truncates).
  #: (value) -> value
  def zr_shift_count(count)
    if count == QNIL
      return zr_raise_no_conversion(count, Machine.bytes("Integer"), 7)
    end
    if !zr_float_p(count)
      return zr_to_int(count)
    end
    n = zr_send(count, Machine.id(:to_int), 0, 0)
    return n if n == QUNDEF || zr_integer_p(n)
    zr_raise_gives(count, Machine.bytes("Integer"), 7, Machine.bytes("#to_int gives "), 14, n)
  end

  # `Integer#bit_length` of a fixnum: the number of bits after the sign.
  # This is the position of the highest set bit of `n` (of `-n - 1` when
  # `n` is negative).
  #: (value) -> value
  def zr_fix_bit_length(v)
    n = zr_fix2long(v)
    if n < 0
      n = 0 - n - 1
    end
    if n == 0
      return zr_fix(0)
    end
    zr_fix(64 - Machine.clz(n))
  end

  # Integer#bit_count (ruby 4.1) of a fixnum: its 1 bits, or nil for a
  # negative one, which has none to count.
  #: (value) -> value
  def zr_fix_bit_count(v)
    n = zr_fix2long(v)
    if n < 0
      return Machine.value(QNIL)
    end
    zr_fix(Machine.popcnt(n))
  end

  #: (bool) -> value
  def zr_bool(b)
    if b
      Machine.value(QTRUE)
    else
      Machine.value(QFALSE)
    end
  end

  #: (value, word, ptr, value, value) -> value
  def zr_int_lt(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if zr_integer_p(other)
      return zr_bool(zr_int_cmp(recv, other) < 0)
    end
    if zr_float_p(other)
      return zr_int_float_relate(recv, zr_float_value(other), 0)
    end
    zr_num_coerce(recv, other, Machine.id(:<), 1)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_int_le(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if zr_integer_p(other)
      return zr_bool(zr_int_cmp(recv, other) <= 0)
    end
    if zr_float_p(other)
      return zr_int_float_relate(recv, zr_float_value(other), 1)
    end
    zr_num_coerce(recv, other, Machine.id(:<=), 1)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_int_gt(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if zr_integer_p(other)
      return zr_bool(zr_int_cmp(recv, other) > 0)
    end
    if zr_float_p(other)
      return zr_int_float_relate(recv, zr_float_value(other), 2)
    end
    zr_num_coerce(recv, other, Machine.id(:>), 1)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_int_ge(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if zr_integer_p(other)
      return zr_bool(zr_int_cmp(recv, other) >= 0)
    end
    if zr_float_p(other)
      return zr_int_float_relate(recv, zr_float_value(other), 3)
    end
    zr_num_coerce(recv, other, Machine.id(:>=), 1)
  end

  # Equality accepts any operand. A Float compares exactly, and any other
  # object that is no Integer answers for itself (rb_num_equal).
  #: (value, word, ptr, value, value) -> value
  def zr_int_eq(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if zr_float_p(other)
      return zr_bool(zr_int_cmp_double(recv, zr_float_value(other)) == 0)
    end
    if zr_special_p(other) || recv == other
      return zr_bool(recv == other)
    end
    if zr_type(other) == T_BIGNUM
      return zr_bool(zr_int_cmp(recv, other) == 0)
    end
    slot = Machine.slot(8)
    Machine.store64(slot, 0, Machine.word(recv))
    r = zr_send(other, Machine.id(:==), 1, slot)
    return r if r == QUNDEF
    zr_bool(r != QNIL && r != QFALSE)
  end

  # `x <=> y` for two Integers, for the core.
  #: (value, value) -> value
  def zr_int_cmp_m(x, y)
    zr_fix(zr_int_cmp(x, y))
  end

  # Compares a fixnum with a double exactly. Returns -1, 0, 1, or 2 for
  # NaN. If the integer part of the double does not fit a fixnum, its sign
  # gives the result. The fixnums are -2**62 up to 2**62 - 1, so -2**62
  # itself compares as a value.
  #: (word, f64) -> word
  def zr_int_float_cmp(n, d)
    if zr_nan_p(d)
      return 2
    end
    if d >= Machine.f64(4886405595696988160)
      return 0 - 1
    end
    if d < -Machine.f64(4886405595696988160)
      return 1
    end
    t = Machine.trunc(d)
    ti = Machine.to_int(t)
    if n < ti
      return 0 - 1
    end
    if n > ti
      return 1
    end
    if d > t
      return 0 - 1
    end
    if d < t
      return 1
    end
    0
  end

  #: (value, f64, word) -> value
  def zr_int_float_relate(v, d, want)
    c = zr_int_cmp_double(v, d)
    if c == 2
      return Machine.value(QFALSE)
    end
    if want == 0
      return zr_bool(c < 0)
    end
    if want == 1
      return zr_bool(c <= 0)
    end
    if want == 2
      return zr_bool(c > 0)
    end
    zr_bool(c >= 0)
  end

  # `Integer#<=>` with a Float. Returns nil for NaN.
  #: (value, value) -> value
  def zr_int_float_spaceship(recv, other)
    c = zr_int_cmp_double(recv, zr_float_value(other))
    if c == 2
      return Machine.value(QNIL)
    end
    zr_fix(c)
  end
end
