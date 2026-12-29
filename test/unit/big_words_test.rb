# frozen_string_literal: true

require "test_helper"
require_relative "../support/harness/kernel_jit"
require_relative "../support/harness/kernel_host"

# The loops of bignum arithmetic (lib/zr/runtime/kernel/big_words.rb),
# compiled and loaded into this ruby, give CRuby's results: the sums, the
# shifts, and the products and quotients by each method, for lengths on both
# sides of the one where the method changes. Many of the words are zero, all
# ones or one bit, where a carry or an estimate of a quotient is at its limit.
class BigWordsTest < Minitest::Test
  SOURCE = File.read(File.join(Zr::Paths::RUNTIME, "kernel/big_words.rb"))
  SPLIT, SQUARE_SPLIT, DIVIDE = %w[BIG_KARATSUBA BIG_SQUARE_KARATSUBA BIG_DIVIDE].map do |name|
    Integer(SOURCE[/^  #{name} = (\d+)$/, 1])
  end
  WORD = 1 << 64
  ONES = WORD - 1
  # The words of a block after the ones that a function may write.
  GUARD = 0x5a5a_dead_beef_5a5a

  # The lengths in words of two factors.
  PRODUCTS = [[1, 1], [3, 2], [SPLIT - 1, SPLIT - 1], [SPLIT, SPLIT], [SPLIT + 1, SPLIT], [(2 * SPLIT) + 1, SPLIT],
              [(2 * SPLIT) + 1, (2 * SPLIT) + 1], [(5 * SPLIT) + 3, (5 * SPLIT) + 3], [(5 * SPLIT) + 3, SPLIT + 7], [300, 45],
              [640, 639]].freeze
  SQUARES = [1, 2, 3, SQUARE_SPLIT - 1, SQUARE_SPLIT, SQUARE_SPLIT + 1, (2 * SQUARE_SPLIT) + 1, (5 * SQUARE_SPLIT) + 3].freeze
  # The lengths in words of a quotient and a divisor.
  QUOTIENTS = [[1, 2], [3, 2], [7, 5], [DIVIDE, DIVIDE - 1], [DIVIDE - 1, DIVIDE], [DIVIDE, DIVIDE], [DIVIDE + 1, (2 * DIVIDE) + 1],
               [(2 * DIVIDE) + 1, DIVIDE + 1], [(3 * DIVIDE) + 5, DIVIDE + 3], [(4 * DIVIDE) + 1, (4 * DIVIDE) + 1], [2, 3 * DIVIDE]].freeze
  ROUNDS = 200

  def self.kernel
    @kernel ||= Zr::Harness::KernelJIT.new("big_words.rb")
  end

  def rounds = ROUNDS
  def products = PRODUCTS
  def squares = SQUARES
  def quotients = QUOTIENTS

  def setup
    @random = Random.new(38)
  end

  def test_sums_and_differences_are_cruby_results
    rounds.times do
      n = 1 + @random.rand(9)
      m = 1 + @random.rand(n)
      x = number(n)
      y = number(m)
      a = block(x, n)
      b = block(y, m)
      out = room(n)
      carry = call(:zr_big_words_add, out, a, n, b, m)
      assert_equal x + y, value(out, n) + (carry << (64 * n))
      borrow = call(:zr_big_words_sub, out, a, n, b, m)
      assert_equal x - y, value(out, n) - (borrow << (64 * n))
      above = call(:zr_big_words_distance, out, a, n, b, m)
      assert_equal [(x - y).abs, x < y], [value(out, n), above != 0]
      z = number(n)
      assert_equal x <=> z, signed(call(:zr_big_words_cmp, a, block(z, n), n))
      assert_equal GUARD, guard(out, n)
    end
  end

  def test_shifts_are_cruby_shifts
    rounds.times do
      n = 1 + @random.rand(9)
      x = number(n)
      a = block(x, n)
      out = room(n)
      s = 1 + @random.rand(63)
      over = call(:zr_big_words_shl, out, a, n, s)
      assert_equal x << s, value(out, n) + (over << (64 * n)), "<< #{s}"
      top = @random.rand(WORD)
      call(:zr_big_words_shr, out, a, n, s, top)
      assert_equal (((top << (64 * n)) + x) >> s) % (WORD**n), value(out, n), ">> #{s}"
      assert_equal GUARD, guard(out, n)
    end
  end

  def test_products_with_one_word_are_cruby_products
    rounds.times do
      n = 1 + @random.rand(9)
      x = number(n)
      y = number(n)
      f = number(1)
      a = block(x, n)
      out = block(y, n)
      over = call(:zr_big_words_add_times, out, a, n, f)
      assert_equal y + (x * f), value(out, n) + (over << (64 * n))
      out = block(y, n)
      over = call(:zr_big_words_sub_times, out, a, n, f)
      assert_equal y - (x * f), value(out, n) - (over << (64 * n))
      over = call(:zr_big_words_times, out, a, n, f, f)
      assert_equal (x * f) + f, value(out, n) + (over << (64 * n))
      assert_equal GUARD, guard(out, n)
    end
  end

  def test_products_are_cruby_products
    products.each do |n, m|
      3.times do |i|
        x = i == 0 ? (WORD**n) - 1 : number(n)
        y = i == 0 ? (WORD**m) - 1 : number(m)
        size = call(:zr_big_words_room, n)
        work = room(size)
        out = room(n + m)
        call(:zr_big_words_mul, out, block(x, n), n, block(y, m), m, work)
        assert_equal x * y, value(out, n + m), "#{n} x #{m} words"
        assert_equal [GUARD, GUARD], [guard(out, n + m), guard(work, size)], "#{n} x #{m} words"
      end
    end
  end

  def test_squares_are_cruby_squares
    squares.each do |n|
      3.times do |i|
        x = i == 0 ? (WORD**n) - 1 : number(n)
        size = call(:zr_big_words_room, n)
        work = room(size)
        out = room(2 * n)
        call(:zr_big_words_square, out, block(x, n), n, work)
        assert_equal x * x, value(out, 2 * n), "#{n} words"
        assert_equal [GUARD, GUARD], [guard(out, 2 * n), guard(work, size)], "#{n} words"
      end
    end
  end

  def test_quotients_by_one_word_are_cruby_quotients
    rounds.times do
      n = 1 + @random.rand(9)
      x = number(n)
      d = number(1) | (1 << 63)
      inverse = call(:zr_big_inverse, d)
      assert_equal (((WORD**2) - 1) / d) - WORD, inverse
      left = @random.rand(d)
      out = room(n)
      rest = call(:zr_big_words_divide_word, out, block(x, n), n, d, inverse, left)
      assert_equal ((left << (64 * n)) + x).divmod(d), [value(out, n), rest]
      assert_equal GUARD, guard(out, n)
    end
  end

  # The remainder is one of zero, the divisor less one and a random one: a
  # quotient word is one too large only next to those.
  def test_quotients_are_cruby_quotients
    quotients.each do |k, m|
      6.times do |i|
        d = number(m) | (1 << ((64 * m) - 1))
        q = i.even? ? number(k) : @random.rand(WORD**k)
        x = (q * d) + [0, d - 1, @random.rand(d)][i % 3]
        inverse = call(:zr_big_inverse_two, d >> (64 * (m - 1)), (d >> (64 * (m - 2))) & ONES)
        assert_equal (((WORD**3) - 1) / (d >> (64 * (m - 2)))) - WORD, inverse
        size = call(:zr_big_words_divide_room, m)
        work = room(size)
        out = room(k)
        rest = block(x, k + m)
        call(:zr_big_words_divide, out, rest, k + m, block(d, m), m, inverse, work)
        assert_equal x.divmod(d), [value(out, k), value(rest, m)], "#{k + m} / #{m} words"
        assert_equal [GUARD] * 3, [guard(out, k), guard(rest, k + m), guard(work, size)], "#{k + m} / #{m} words"
      end
    end
  end

  private

  # A kernel function's result as an unsigned word, 1 for true. A block stays
  # in a local of its caller, because GC frees one that nothing holds.
  def call(name, *args)
    result = self.class.kernel.call(name.to_s, *args.map(&:to_i))
    return result.to_int % WORD if result.respond_to?(:to_int)

    result == true ? 1 : 0
  end

  def signed(word) = word >= WORD / 2 ? word - WORD : word

  # A number of exactly `n` words.
  def number(n)
    words = Array.new(n) { [0, 1, ONES, ONES - 1, 1 << 63, (1 << 63) - 1].fetch(@random.rand(12)) { @random.rand(WORD) } }
    words[-1] = 1 if words.last.zero?
    words.reverse.inject(0) { |all, word| (all * WORD) + word }
  end

  def room(n) = Fiddle::Pointer.malloc((n + 1) * 8, Fiddle::RUBY_FREE).tap { |b| b[n * 8, 8] = [GUARD].pack("Q<") }

  def block(number, n) = room(n).tap { |b| b[0, n * 8] = Array.new(n) { |i| (number >> (64 * i)) & ONES }.pack("Q<*") }

  def value(block, n) = block[0, n * 8].unpack("Q<*").reverse.inject(0) { |all, word| (all * WORD) + word }

  def guard(block, n) = block[n * 8, 8].unpack1("Q<")
end

# The same loops, with the kernel's Ruby run on CRuby (`Machine::Host`),
# over the shorter lengths: the host runs each word operation as a call.
class BigWordsHostTest < BigWordsTest
  def self.kernel
    @kernel ||= Zr::Harness::KernelHost.new("big_words.rb")
  end

  def rounds = 20
  def products = PRODUCTS.select { |n, m| n * m <= 1_300 }
  def squares = SQUARES.select { |n| n <= 70 }
  def quotients = QUOTIENTS.select { |k, m| k * m <= 2_500 }
end
