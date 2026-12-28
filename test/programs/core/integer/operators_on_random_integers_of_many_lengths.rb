# Each line has a checksum of the results of one operator, over pairs of
# Integers from a fixed seed. Many of them have long runs of 0 or 1 bits, or
# a length next to a multiple of 64 bits, where a carry goes far and an
# estimate of a quotient is at its limit.
RANDOM = Random.new(4100)

def bits(n) = n.zero? ? 0 : RANDOM.bytes((n + 7) / 8).unpack1("H*").to_i(16) >> (-n % 8)

def number(limit)
  n = case RANDOM.rand(8)
      when 0 then RANDOM.rand(8)
      when 1 then 60 + RANDOM.rand(8)
      when 2, 3 then (64 * (1 + RANDOM.rand((limit / 64) + 1))) + RANDOM.rand(3) - 1
      else 1 + RANDOM.rand(limit)
      end
  value = case RANDOM.rand(8)
          when 0 then 1 << n
          when 1 then (1 << n) - 1
          when 2 then (1 << n) + 1
          when 3 then bits((n / 2) + 1) << (n / 2)
          when 4 then ((1 << n) - 1) ^ (bits(8) << RANDOM.rand(n + 1))
          else bits(n)
          end
  RANDOM.rand(2).zero? ? value : -value
end

# A checksum that needs no Integer past a machine word.
def sum(value) = value.inspect.each_byte.inject(7) { |sum, byte| ((sum * 31) + byte) & 0xffff_ffff }

def result
  yield
rescue ZeroDivisionError, RangeError => e
  [e.class, e.message]
end

OPERATORS = {
  "+" => ->(x, y) { x + y },
  "-" => ->(x, y) { x - y },
  "*" => ->(x, y) { [x * y, x * x] },
  "/ %" => ->(x, y) { [x / y, x % y, x.divmod(y), x.remainder(y), x.div(y), x.modulo(y)] },
  "& | ^ ~" => ->(x, y) { [x & y, x | y, x ^ y, ~x] },
  "-@ abs" => ->(x, _) { [-x, x.abs, x.succ, x.pred] },
  "<=>" => ->(x, y) { [x <=> y, x == y, x < y, x <= y, x > y, x >= y, x.eql?(y), x == y - y + x, [x, y, 0].minmax] },
  "hash" => ->(x, y) { [x.hash == (x + y - y).hash, { x => 1, y => 2 }[-(-x)], [x, y, -(-x)].uniq.size] },
  "<< >>" => ->(x, y) { [0, 1, 63, 64, 65, 130, y & 255].flat_map { |n| [x << n, x >> n, x << -n, x >> -n] } },
  "to_s" => ->(x, y) { [x.to_s, x.to_s(2), x.to_s(8), x.to_s(16), x.to_s(32), x.to_s(2 + (y.abs % 35))] },
  "to_i" => ->(x, y) { [10, 2, 8, 16, 32, 2 + (y.abs % 35)].map { |base| x.to_s(base).to_i(base) == x } },
  "Integer()" => lambda { |x, _|
    [Integer(x.to_s), Integer("0x#{x.abs.to_s(16)}"), "0b#{x.abs.to_s(2)}".to_i(0), "0#{x.abs.to_s(8)}".oct, "#{x}_7_".to_i]
  },
  "to_f" => ->(x, y) { [x.to_f, x.fdiv(y), x.to_f.to_i, x + 0.5, x * y.to_f, x <=> y.to_f, x <=> x.to_f, x < x.to_f, x.to_f > x] },
  "bits" => ->(x, y) { [x.bit_length, x.even?, x.odd?, x[0], x[y & 511], x[y & 511, 70], x[3..90], x.size, x.abs.bit_count] },
  "digits" => ->(x, y) { [x.abs.digits, x.abs.digits(2 + (y.abs % 1000)), x.abs.digits(1 << 70)] },
  "gcd" => ->(x, y) { [x.gcd(y), x.lcm(y), (x * 1_000_000_007).gcd(y * 1_000_000_007), (x * y).gcd(y * y)] },
  "**" => ->(x, y) { [x**2, x**3, x**(y & 7), 2**(x & 255), (-6)**(x & 63), 10**(x & 63)] },
  "pow" => ->(x, y) { [x.pow(y & 0xffff, y), x.pow(y.abs, 1_000_000_007), 3.pow(x.abs, y | 1), x.pow(x.abs & 0xffff_ffff_ffff_ffff, -y)] },
  "sqrt" => ->(x, _) { Integer.sqrt(x.abs) },
  "round" => ->(x, y) { [x.round(-(y & 31)), x.floor(-(y & 31)), x.ceil(-(y & 31)), x.round(-(y & 31), half: :even)] },
  "Marshal" => ->(x, _) { [Marshal.dump(x), Marshal.load(Marshal.dump(x)) == x, [x.abs].pack("w")] }
}

[90, 300, 1500, 9000].each do |limit|
  pairs = Array.new(limit < 1000 ? 60 : 12) { [number(limit), number(RANDOM.rand(3).zero? ? 80 : limit)] }
  puts "up to #{limit} bits"
  OPERATORS.each do |name, operator|
    puts "  #{name}: #{sum(pairs.map { |x, y| sum(result { operator.call(x, y) }) })}"
  end
end
