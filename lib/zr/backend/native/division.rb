# frozen_string_literal: true

module Zr
  module Backend
    module Native
      # Division of a 64-bit word by a constant without the divide
      # instruction, which takes several times as long as a multiplication:
      # the quotient is in the high half of the product with a reciprocal of
      # the constant, rounded up (Granlund and Montgomery, "Division by
      # Invariant Integers using Multiplication", 1994).
      module Division
        # q = high(magic * (x >> pre)) >> post. With `add`, the magic number
        # has a bit more than a word has, and q = (((x - high) >> 1) + high)
        # >> post.
        Unsigned = Data.define(:magic, :pre, :post, :add)
        # q = (high(magic * x) >> post) + (x < 0 ? 1 : 0), where `high` is of
        # the product of `x` with a magic number that has no sign.
        Signed = Data.define(:magic, :post)

        WORD = 1 << 64

        # For a divisor above 1 that is no power of two.
        #: (Integer divisor) -> Unsigned
        def self.unsigned(divisor)
          magic, post = reciprocal(divisor, 0)
          return Unsigned.new(magic: magic, pre: 0, post: post, add: false) if magic < WORD

          # A shift of an even divisor leaves the magic number a bit more.
          pre = (divisor & -divisor).bit_length - 1
          return Unsigned.new(magic: magic - WORD, pre: 0, post: post - 1, add: true) if pre.zero?

          magic, post = reciprocal(divisor >> pre, pre)
          Unsigned.new(magic: magic, pre: pre, post: post, add: false)
        end

        # For a divisor from 3 to 2**63 - 1 that is no power of two.
        #: (Integer divisor) -> Signed
        def self.signed(divisor)
          magic, post = reciprocal(divisor, 1)
          Signed.new(magic: magic, post: post)
        end

        # The least `post` where 2**(64 + post) / divisor, rounded up, is near
        # enough for each number of 64 - `spare` bits, and that number.
        #: (Integer divisor, Integer spare) -> [Integer, Integer]
        def self.reciprocal(divisor, spare)
          post = 0
          post += 1 until -(WORD << post) % divisor <= 1 << (post + spare)
          [((WORD << post) / divisor) + 1, post]
        end
        private_class_method :reciprocal
      end
    end
  end
end
