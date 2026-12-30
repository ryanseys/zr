# frozen_string_literal: true

require "test_helper"
require "digest"
require_relative "../support/harness/kernel_jit"

# The functions of Math and `Float ** y` (lib/zr/runtime/kernel/math_*.rb)
# round right, as CORE-MATH's C does, which they are ported from. That C is
# not here: DIGESTS has what it gave for the same inputs.
class CoreMathTest < Minitest::Test
  INF = Float::INFINITY
  NAN = Float::NAN

  # The files alone, compiled for this host. An x86_64 machine has a
  # multiply-and-add instruction or none: `fused` lets the code see it.
  KERNELS = Hash.new do |kernels, fused|
    arch = Zr::Target.default.arch
    kernels[fused] = Zr::Harness::KernelJIT.new("math_*.rb", "imports.rb", "arch/#{arch}/{float,context}.rb").tap do |kernel|
      kernel.call("zr_arch_start") if fused
    end
  end

  # Zeros, infinities, NaN, the ends of the range, small integers, and
  # powers of two and ten.
  SPECIAL = ([0.0, INF, NAN, Float::MAX, Float::MIN, Float::MIN.prev_float, 5.0e-324, 1.0e-320, 1.0.next_float, 1.0.prev_float] +
             (1..200).map(&:to_f) + (1..60).map { |i| i / 8.0 } + (0..22).map { |i| 10.0**i } +
             (-1074..1023).step(9).map { |i| Math.ldexp(1.0, i) }).flat_map { |x| [x, -x] }.freeze

  # For each function the range of its random inputs, and the first digits
  # of the SHA-256 of the results of the C.
  DIGESTS = {
    exp: [-20.0..20.0, "f9ff1e82f003fa11"],
    expm1: [-5.0..5.0, "02b33b86d487dab0"],
    log: [0.001..100.0, "6b381c34597c97b5"],
    log2: [0.001..100.0, "279b3f5ff71b84d1"],
    log10: [0.001..100.0, "96635ff0a239a1ed"],
    log1p: [-0.9..20.0, "c7cbe343d95a9eb7"],
    cbrt: [-100.0..100.0, "287aac6b0f7d9703"],
    sinh: [-10.0..10.0, "7333daf52e404c3c"],
    cosh: [-10.0..10.0, "f8f5cb3cdcde6643"],
    tanh: [-5.0..5.0, "843d3069d438b0f0"],
    asinh: [-100.0..100.0, "44f38f1ba8911185"],
    acosh: [1.0..100.0, "df9f3468f506bbf5"],
    atanh: [-1.0..1.0, "f59acbda7cd3aa5a"],
    asin: [-1.0..1.0, "e00d54b3ff94f85a"],
    acos: [-1.0..1.0, "415b5e45e3fe7c65"],
    atan: [-6.0..6.0, "f637a9f048e099b8"],
    erf: [-4.0..4.0, "6b82d5a9b3a33d5e"],
    erfc: [-4.0..27.0, "2015185d3e9ed38d"],
    gamma: [-20.0..100.0, "faa0a36045872d6f"],
    lgamma: [-12.0..100.0, "cf7ba7723687b082"],
    sin: [-20.0..20.0, "d4084dd9491982db"],
    cos: [-20.0..20.0, "3c29e06634078be2"],
    tan: [-20.0..20.0, "5cf4d7c9f747b57f"],
    pow: [0.0..100.0, "e6f5acd7ee12ff3e"],
    atan2: [-5.0..5.0, "c270c7629c91ebb5"],
    hypot: [-1000.0..1000.0, "9a6e1bd207322182"]
  }.freeze

  # Inputs whose result is so near the middle of two doubles that only the
  # last step of the function can tell the side, and the result.
  HARD = {
    exp: [[0.00010538831410138832, 1.000105393867645], [0.005528277479060492, 1.0055435866030302]],
    expm1: [[0.37641383522340355, 0.4570499876285424], [0.3864676908333609, 0.47177284454410945]],
    cosh: [[0.5069751491863607, 1.131288143314319], [1.9132766022536596, 3.461424127615681]],
    tanh: [[0.2090839974007307, 0.2060895682174111], [0.29014730604948313, 0.28227038751434835]],
    asinh: [[0.25095092344066056, 0.24838888947707172], [0.5445798791696527, 0.520725822544786]],
    asin: [[0.00010763481001671434, 0.00010763481022454375], [1.5728569292736223e-07, 1.5728569292736287e-07]],
    erf: [[2.825452684614103e-15, 3.188181946932642e-15], [5.906537299585213e-13, 6.664813638524541e-13]],
    erfc: [[10.320641227005803, 2.9960597181104564e-48], [13.193582885893838, 1.076241874870638e-77]],
    gamma: [[-119.97287233853132, 6.283052177379696e-198], [-111.19015000846295, 1.2925504810995213e-180]],
    sinh: [[0.31388071487577524, 0.3190601423468649]],
    atan: [[0.008233142193297766, 0.008232956174029788]],
    acos: [[0.08298723566019295, 1.4877135408445967]]
  }.freeze

  DIGESTS.each_key do |name|
    define_method(:"test_#{name}_rounds_right") do
      assert_equal DIGESTS[name].last, digest(name, KERNELS[true])
      HARD.fetch(name, []).each { |x, want| assert_same_bits want, call(name, x), "#{name}(#{x})" }
    end
  end

  def test_without_the_instruction_the_digits_are_the_same
    kernel = KERNELS[false]

    %i[exp log pow sin gamma].each { |name| assert_equal DIGESTS[name].last, digest(name, kernel), name }
  end

  # The slow path of a function gives what the fast path gives, where that
  # one can tell.
  SLOW = {
    exp: -20.0..20.0, expm1: -5.0..5.0, sinh: 0.001..0.24, cosh: 0.001..0.12, tanh: 0.01..0.24, asinh: 0.01..0.2,
    lgamma: 2.1..60.0, tan: 0.1..20.0
  }.freeze

  def test_the_slow_paths_agree_with_the_fast_ones
    rng = Random.new(2)
    SLOW.each do |name, range|
      500.times do
        x = rng.rand(range)

        assert_same_bits call(name, x), KERNELS[true].call("zr_#{name}_slow", x), "#{name}(#{x})"
      end
    end
    500.times do
      x = rng.rand(0.1..9.0)
      y = rng.rand(-50.0..50.0)

      assert_same_bits call(:pow, x, y), KERNELS[true].call("zr_pow_slow", x, y), "#{x} ** #{y}"
      assert_same_bits call(:pow, x, y), KERNELS[true].call("zr_pow_last", x, y), "#{x} ** #{y}"
    end
  end

  # A result of 54 bits is a double or the middle of two.
  def test_pow_rounds_the_middle_of_two_doubles_to_even
    [[3.0, 34.0, 3**34], [9.0, 17.0, 3**34], [81.0, 8.5, 3**34], [6561.0, 4.25, 3**34], [5.0, 23.0, 5**23], [25.0, 11.5, 5**23],
     [3.0 * (2.0**-32), 34.0, Rational(3**34, 2**1088)], [2.0, -1075.0, 0], [-3.0, 33.0, -(3**33)]].each do |x, y, want|
      assert_same_bits want.to_f, call(:pow, x, y), "#{x} ** #{y}"
    end
  end

  def test_the_sign_of_gamma
    { 0.0 => 1, 3.5 => 1, -0.5 => -1, -1.5 => 1, -2.5 => -1, -1.0 => 1, -INF => 1, -5.0e-324 => -1 }.each do |x, sign|
      assert_equal sign, KERNELS[true].call("zr_gamma_sign", x), x.inspect
    end
    assert_equal(-1, KERNELS[true].call("zr_gamma_sign", -0.0))
  end

  # The multiply-and-add of a machine that has none.
  def test_fma_is_exact_without_the_instruction
    rng = Random.new(32)
    edges = [0.0, -0.0, INF, -INF, NAN, 1.0, -1.0, 5.0e-324, Float::MIN, Float::MAX, 1.0 + Float::EPSILON, 2.0**-537, 3.0]
    triples = edges.product(edges, edges) +
              Array.new(1500) { [random_double(rng), random_double(rng), random_double(rng)] } +
              Array.new(1500) do
                x = (rng.rand - 0.5) * 100
                y = (rng.rand - 0.5) * 100
                # z near -x*y: the sum cancels.
                [x, y, -(x * y) * (1 + ((rng.rand - 0.5) * 1.0e-14))]
              end +
              Array.new(1000) { [(rng.rand + 0.5) * 2.0**-520, (rng.rand + 0.5) * 2.0**-520, (rng.rand - 0.5) * 2.0**-1030] } +
              Array.new(500) { [(rng.rand + 0.5) * 2.0**512, (rng.rand + 0.5) * 2.0**511, -(rng.rand * Float::MAX)] } +
              [[2.0**-537, 2.0**-537, 0.0], [Float::MIN, 0.5, 0.0], [Float::MIN, 1.0 - (Float::EPSILON / 2), 0.0],
               [Float::MIN, 1.0 - (Float::EPSILON / 4), Float::MIN.prev_float * 0], [1.0 + Float::EPSILON, 1.0 - Float::EPSILON, -1.0],
               [Float::MAX, 2.0, -Float::MAX], [Float::MAX, 1.0 + Float::EPSILON, 0.0], [0.1, 10.0, -1.0]]
    fma = Fiddle::Function.new(Fiddle::Handle::DEFAULT["fma"], [Fiddle::TYPE_DOUBLE] * 3, Fiddle::TYPE_DOUBLE)
    bad = triples.filter_map do |x, y, z|
      want = fma.call(x, y, z)
      got = KERNELS[true].call("zr_fma", x, y, z)
      "fma(#{x}, #{y}, #{z}) = #{got}, not #{want}" if bits(want) != bits(got)
    end

    assert_empty bad.first(10), "#{bad.size} of #{triples.size} differ"
  end

  private

  def call(name, *) = KERNELS[true].call("zr_#{name}", *)

  def bits(x) = x.nan? ? "NaN" : [x].pack("E")

  def assert_same_bits(want, got, message) = assert_equal(bits(want), bits(got), "#{message} = #{got}, not #{want}")

  def digest(name, kernel) = Digest::SHA256.hexdigest(inputs(name).map { |args| bits(kernel.call("zr_#{name}", *args)) }.join)[0, 16]

  # The special values, 2,000 numbers of the range and 1,000 of any size.
  def inputs(name)
    rng = Random.new(1)
    range = DIGESTS[name].first
    return SPECIAL.zip + Array.new(2000) { [rng.rand(range)] } + Array.new(1000) { [random_double(rng)] } unless PAIRS.key?(name)

    few = SPECIAL.first(30) + [0.5, -0.5, 2.5, 1.0e300, -1.0e300]
    few.product(few) + Array.new(2000) { [rng.rand(range), rng.rand(PAIRS[name])] } +
      Array.new(500) { [random_double(rng), random_double(rng)] } + Array.new(500) { [1 + (rng.rand(-1.0..1.0) * 1.0e-6), rng.rand(-1.0e9..1.0e9)] }
  end

  # The range of the second number of a function that takes two.
  PAIRS = { pow: -100.0..100.0, atan2: -5.0..5.0, hypot: -1000.0..1000.0 }.freeze

  # A double of random bits: any exponent and sign.
  def random_double(rng)
    loop do
      x = [rng.rand(2**64)].pack("Q").unpack1("D")
      return x if x.finite?
    end
  end
end
