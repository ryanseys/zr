# frozen_string_literal: true
# shareable_constant_value: literal

# Derived from prism's C (MIT); see THIRD_PARTY_NOTICES.md.

module Prism
  module Ruby
    # xxh3.c: the 64-bit XXH3 hash of a source, with the default secret and
    # seed 0 (Prism::Source#checksum).
    module XXH3
      MASK64 = 0xFFFF_FFFF_FFFF_FFFF
      MASK32 = 0xFFFF_FFFF

      PRIME32_1 = 0x9E3779B1
      PRIME32_2 = 0x85EBCA77
      PRIME32_3 = 0xC2B2AE3D
      PRIME64_1 = 0x9E3779B185EBCA87
      PRIME64_2 = 0xC2B2AE3D27D4EB4F
      PRIME64_3 = 0x165667B19E3779F9
      PRIME64_4 = 0x85EBCA77C2B2AE63
      PRIME64_5 = 0x27D4EB2F165667C5
      PRIME_MX1 = 0x165667919E3779F9
      PRIME_MX2 = 0x9FB21C651E98DF25

      SECRET = [
        "b8fe6c3923a44bbe7c01812cf721ad1cded46de9839097db7240a4a4b7b3671f" \
        "cb79e64eccc0e578825ad07dccff7221b8084674f743248ee03590e6813a264c" \
        "3c2852bb91c300cb88d0658b1b532ea371644897a20df94e3819ef46a9deacd8" \
        "a8fa763fe39c343ff9dcbbc7c70b4f1d8a51e04bcdb45931c89f7ec9d9787364" \
        "eac5ac8334d3ebc3c581a0fffa1363eb170ddd51b7f0da49d316552629d4689e" \
        "2b16be587d47a1fc8ff8b8d17ad031ce45cb3a8f95160428afd7fbcabb4b407e"
      ].pack("H*").freeze

      # The bytes of a stripe, and the stripes and bytes of a block.
      STRIPE = 64
      STRIPES_PER_BLOCK = (SECRET.bytesize - STRIPE) / 8
      BLOCK = STRIPE * STRIPES_PER_BLOCK

      # The secret's words that each stripe of a block mixes in.
      STRIPE_SECRETS = Array.new(STRIPES_PER_BLOCK) { |index| SECRET.unpack("Q<8", offset: index * 8).freeze }.freeze
      SCRAMBLE_SECRET = SECRET.unpack("Q<8", offset: SECRET.bytesize - STRIPE).freeze
      LAST_SECRET = SECRET.unpack("Q<8", offset: SECRET.bytesize - 71).freeze
      MERGE_SECRET = SECRET.unpack("Q<8", offset: 11).freeze

      module_function

      # pm_xxh3
      def hash(input)
        length = input.bytesize
        if length == 0 then avalanche_xxh64(secret64(56) ^ secret64(64))
        elsif length <= 3 then hash_1to3(input, length)
        elsif length <= 8 then hash_4to8(input, length)
        elsif length <= 16 then hash_9to16(input, length)
        elsif length <= 240 then hash_17to240(input, length)
        else hash_large(input, length)
        end
      end

      def read32(bytes, at) = bytes.unpack1("L<", offset: at)
      def read64(bytes, at) = bytes.unpack1("Q<", offset: at)
      def secret64(at) = read64(SECRET, at)
      def rotate(value, by) = ((value << by) | (value >> (64 - by))) & MASK64

      # XXH3_mul128_fold64
      def fold(left, right)
        product = left * right
        (product & MASK64) ^ (product >> 64)
      end

      def avalanche(value)
        value ^= value >> 37
        value = (value * PRIME_MX1) & MASK64
        value ^ (value >> 32)
      end

      def avalanche_xxh64(value)
        value ^= value >> 33
        value = (value * PRIME64_2) & MASK64
        value ^= value >> 29
        value = (value * PRIME64_3) & MASK64
        value ^ (value >> 32)
      end

      def hash_1to3(input, length)
        combined = input.getbyte(length - 1) | (length << 8) | (input.getbyte(0) << 16) | (input.getbyte(length >> 1) << 24)
        avalanche_xxh64(read32(SECRET, 0) ^ read32(SECRET, 4) ^ combined)
      end

      def hash_4to8(input, length)
        combined = read32(input, length - 4) | (read32(input, 0) << 32)
        value = secret64(8) ^ secret64(16) ^ combined
        value ^= rotate(value, 49) ^ rotate(value, 24)
        value = (value * PRIME_MX2) & MASK64
        value ^= (value >> 35) + length
        value = (value * PRIME_MX2) & MASK64
        value ^ (value >> 28)
      end

      def hash_9to16(input, length)
        low = secret64(24) ^ secret64(32) ^ read64(input, 0)
        high = secret64(40) ^ secret64(48) ^ read64(input, length - 8)
        swapped = [low].pack("Q<").unpack1("Q>")
        avalanche((length + swapped + high + fold(low, high)) & MASK64)
      end

      def hash_17to240(input, length)
        accumulator = length * PRIME64_1
        if length <= 128
          ((length - 1) / 32).downto(0) do |index|
            accumulator += mix(input, index * 16, index * 32) + mix(input, length - index * 16 - 16, index * 32 + 16)
          end
        else
          8.times { |index| accumulator += mix(input, index * 16, index * 16) }
          accumulator = avalanche(accumulator & MASK64)
          (8...(length >> 4)).each { |index| accumulator += mix(input, index * 16, (index - 8) * 16 + 3) }
          accumulator += mix(input, length - 16, 119)
        end
        avalanche(accumulator & MASK64)
      end

      def mix(input, at, secret) = fold(read64(input, at) ^ secret64(secret), read64(input, at + 8) ^ secret64(secret + 8))

      def hash_large(input, length)
        accumulators = [PRIME32_3, PRIME64_1, PRIME64_2, PRIME64_3, PRIME64_4, PRIME32_2, PRIME64_5, PRIME32_1]
        blocks = (length - 1) / BLOCK

        blocks.times do |block|
          STRIPE_SECRETS.each_with_index { |secret, index| accumulate(accumulators, input, block * BLOCK + index * STRIPE, secret) }
          scramble(accumulators)
        end

        last = blocks * BLOCK
        ((length - last - 1) / STRIPE).times { |index| accumulate(accumulators, input, last + index * STRIPE, STRIPE_SECRETS[index]) }
        accumulate(accumulators, input, length - STRIPE, LAST_SECRET)

        result = length * PRIME64_1
        4.times do |index|
          low = accumulators[index * 2] & MASK64
          high = accumulators[index * 2 + 1] & MASK64
          result += fold(low ^ MERGE_SECRET[index * 2], high ^ MERGE_SECRET[index * 2 + 1])
        end
        avalanche(result & MASK64)
      end

      # The sums are not cut to 64 bits here: a block adds too few to matter,
      # and `scramble` and the end of the hash cut them.
      def accumulate(accumulators, input, at, secret)
        words = input.unpack("Q<8", offset: at)
        index = 0
        while index < 8
          word = words[index]
          value = word ^ secret[index]
          accumulators[index ^ 1] += word
          accumulators[index] += (value & MASK32) * (value >> 32)
          index += 1
        end
      end

      def scramble(accumulators)
        accumulators.each_with_index do |accumulator, index|
          accumulator &= MASK64
          accumulator ^= accumulator >> 47
          accumulator ^= SCRAMBLE_SECRET[index]
          accumulators[index] = (accumulator * PRIME32_1) & MASK64
        end
      end
    end
  end
end
