# frozen_string_literal: true

require_relative "terms"

module Zr
  module IR
    module Passes
      class Versions
        # What is known at a point of a function. A fact is `[set, clear,
        # number]` for a term: the bits that are set, the bits that are clear,
        # and the number that the term is, or nil. One more bit, `NONZERO`,
        # says that the term is not zero, or that it is.
        #
        # `known` finds what the facts say of a term, also through the
        # operations that it is made of. `learn` adds what a branch shows. A
        # fact about a value holds to the end. One about a word of the memory
        # ends when something writes the word.
        class Facts
          # @rbs @terms: Terms
          # @rbs @seen: Hash[Integer, fact?]

          # The bits that a fact has. The highest bits of a word are not in
          # it, so that each mask is a small Integer.
          NONZERO = 1 << 60
          LOW = NONZERO - 1
          ALL = LOW | NONZERO
          # The bits of a word that no fact has.
          HIGH = 0xF << 60
          NEGATED = { "eq" => "ne", "ne" => "eq", "ult" => "uge", "uge" => "ult", "ugt" => "ule", "ule" => "ugt",
                      "slt" => "sge", "sge" => "slt", "sgt" => "sle", "sle" => "sgt" }.freeze

          # The fact that a term is the number `n`.
          #: (Integer n) -> fact
          def self.number(n)
            low = n & LOW
            fact = n.zero? ? [0, ALL, 0] : [low | NONZERO, ~low & LOW, n] #: fact
            fact.freeze
            fact
          end

          YES = number(1)
          NO = number(0)

          # Whether `weak` follows from `strong`.
          #: (fact strong, fact weak) -> bool
          def self.implies?(strong, weak)
            (weak[0] & ~strong[0]).zero? && (weak[1] & ~strong[1]).zero? && (weak[2].nil? || weak[2] == strong[2])
          end

          # What holds in both.
          #: (Hash[Integer, fact] one, Hash[Integer, fact] other) -> Hash[Integer, fact]
          def self.meet(one, other)
            one, other = other, one if other.size < one.size
            both = {} #: Hash[Integer, fact]
            one.each do |t, fact|
              held = other[t] or next
              same = fact.equal?(held) ? fact : common(fact, held)
              both[t] = same if same
            end
            both
          end

          #: (fact one, fact other) -> fact?
          def self.common(one, other)
            set = one[0] & other[0]
            clear = one[1] & other[1]
            [set, clear, one[2] == other[2] ? one[2] : nil] unless (set | clear).zero?
          end

          # What two facts of one term say together. Two that cannot both hold
          # are on a way that never runs.
          #: (fact? one, fact? other) -> fact?
          def self.both(one, other)
            return one || other unless one && other
            return one if one[2]
            return other if other[2]

            [one[0] | other[0], one[1] | other[1], nil]
          end

          # What holds after ways with the facts `list` meet.
          #: (Terms terms, Array[Facts] list) -> Facts
          def self.join(terms, list)
            first = list[0]
            return first if list.size == 1

            first.settle
            values = first.values
            words = first.words
            written = first.written
            list.drop(1).each do |facts|
              facts.settle
              values = meet(values, facts.values)
              words = meet(words, facts.words)
              written |= facts.written
            end
            Facts.new(terms, values, words, written: written, shown: first.shown)
          end

          # The facts about terms that are made of values only.
          attr_reader :values #: Hash[Integer, fact]
          # The facts about terms with a word of the memory.
          attr_reader :words #: Hash[Integer, fact]
          # The terms of the values that depend on words of the memory
          # (`Terms#of`).
          attr_reader :now #: Hash[String, Integer]
          # The regions that something wrote on the way.
          attr_reader :written #: Integer
          # What the branches showed, for a caller that asks for it.
          attr_accessor :shown #: Shown?

          # @rbs (Terms terms, ?Hash[Integer, fact] values, ?Hash[Integer, fact] words, ?now: Hash[String, Integer],
          #       ?written: Integer, ?shown: Shown?) -> void
          def initialize(terms, values = {}, words = {}, now: {}, written: 0, shown: nil)
            @terms = terms
            @values = values
            @words = words
            @now = now
            @written = written
            @shown = shown
            @seen = {}
          end

          # The same facts again, for one side of a branch.
          #: () -> Facts
          def copy = Facts.new(@terms, @values.dup, @words.dup, now: @now.dup, written: @written, shown: @shown)

          # Moves what is known of each loaded value from its word to the
          # value itself, where ways meet that can have read different words.
          #: () -> void
          def settle
            @now.each do |v, t|
              next unless @terms.ops[t] == :load && (fact = known(t))

              @values[@terms.leaf(v)] = fact
            end
            @now.clear
          end

          # The term of the value `v` here.
          #: (String v) -> Integer
          def term(v) = @terms.of(v, @now)

          # The fact that is held for `t`, or nil.
          #: (Integer t) -> fact?
          def held(t) = (@terms.regions[t].zero? ? @values : @words)[t]

          # Sets the fact of `t`.
          #: (Integer t, fact fact) -> void
          def hold(t, fact)
            (@terms.regions[t].zero? ? @values : @words)[t] = fact
            @seen.clear
          end

          # What is known of `t`, or nil.
          #: (Integer t) -> fact?
          def known(t)
            @seen.fetch(t) do
              fact = held(t)
              fact = Facts.both(fact, derived(t)) unless fact && fact[2]
              @seen[t] = fact
            end
          end

          # Whether `t` is other than zero, or nil.
          #: (Integer t) -> bool?
          def truth(t)
            fact = known(t) or return
            value = fact[2]
            return !value.zero? if value

            true if fact[0].anybits?(NONZERO)
          end

          # What the instruction `i` changes.
          #: (Inst i) -> void
          def pass(i)
            case i.op
            when :load, :gates
              word = @terms.word(i, @now)
              @now[i.results[0]] = word if word
            when :store
              forget(@terms.writes(i))
              word = @terms.written(i, @now) or return
              fact = known(term(i.args[0])) or return
              hold(word, fact)
            when :call, :call_indirect, :gates_set, :gates_enter then forget(@terms.writes(i))
            end
          end

          # Something writes the words of the regions `bits`: what is known
          # of them ends. A value that was loaded before keeps its facts.
          #: (Integer bits) -> void
          def forget(bits)
            return if bits.zero?

            @written |= bits
            regions = @terms.regions
            @now.delete_if do |v, t|
              next false unless regions[t].anybits?(bits)

              fact = known(t) if @terms.ops[t] == :load
              @values[@terms.leaf(v)] = fact if fact
              true
            end
            @words.delete_if { |t, _| regions[t].anybits?(bits) }
            @seen.clear
          end

          # Adds what a branch on `t` shows: on one side `t` is zero, and on the
          # other (`truth`) it is not.
          #: (Integer t, bool truth) -> void
          def learn(t, truth)
            @seen.clear
            holds(t, truth)
            @seen.clear
          end

          private

          #: (Integer t, bool truth) -> void
          def holds(t, truth)
            return compared(t, truth ? "ne" : "eq", 0) unless @terms.flags[t]

            add(t, truth ? YES : NO)
            a, b = @terms.operands[t]
            case @terms.ops[t]
            when :band
              return both_hold(a, b, true) if truth

              holds(b, false) if truth(a)
              holds(a, false) if truth(b)
            when :bor
              return both_hold(a, b, false) unless truth

              holds(b, true) if truth(a) == false
              holds(a, true) if truth(b) == false
            when :icmp
              number = @terms.number(b) or return
              cond = @terms.data[t]
              compared(a, truth ? cond : NEGATED.fetch(cond), number)
            end
          end

          #: (Integer a, Integer b, bool truth) -> void
          def both_hold(a, b, truth)
            holds(a, truth)
            holds(b, truth)
          end

          # The compare `a cond n` holds.
          #: (Integer a, String cond, Integer n) -> void
          def compared(a, cond, n)
            case cond
            when "eq" then assume(a, Facts.number(n))
            when "ne"
              return unless n.zero?

              one = only_bit(a)
              assume(a, one ? [one | NONZERO, 0, nil] : [NONZERO, 0, nil])
            when "ugt" then assume(a, [NONZERO, 0, nil])
            when "uge" then assume(a, [NONZERO, 0, nil]) if n.positive?
            when "ule" then assume(a, [0, LOW & ~((1 << n.bit_length) - 1), nil]) if n <= LOW
            when "ult" then assume(a, [0, LOW & ~((1 << (n - 1).bit_length) - 1), nil]) if n.positive? && n <= LOW
            end
          end

          # The only bit that `t` can have, or nil.
          #: (Integer t) -> Integer?
          def only_bit(t)
            return unless @terms.ops[t] == :band && (mask = @terms.number(@terms.operands[t][1]))

            mask if mask <= LOW && mask.positive? && (mask & (mask - 1)).zero?
          end

          # Adds `fact` to `t`, and to the terms that it is made of.
          #: (Integer t, fact fact) -> void
          def assume(t, fact)
            add(t, fact)
            set, clear, = fact
            a, b = @terms.operands[t]
            case @terms.ops[t]
            when :band
              number = @terms.number(b)
              if number
                assume(a, [set, clear & (number & LOW), nil])
              else
                part = [set, 0, nil] #: fact
                assume(a, part)
                assume(b, part)
              end
            when :bor
              low = clear & LOW
              return if low.zero?

              assume(a, [0, low, nil])
              assume(b, [0, low, nil])
            when :uextend
              bits = @terms.bits(a)
              # A bit that the operand cannot have is set only on a way that
              # never runs.
              assume(a, fact[2] ? fact : [set, clear & (bits | NONZERO), nil]) if (set & LOW & ~bits).zero?
            end
          end

          # Notes `fact` for a term that later code can ask for.
          #: (Integer t, fact fact) -> void
          def add(t, fact)
            return if @terms.ops[t] == :const || (fact[0] | fact[1]).zero?

            table = @terms.regions[t].zero? ? @values : @words
            table[t] = Facts.both(table[t], fact) || fact
            @shown&.add(t, fact, @written)
          end

          # What the operands of `t` say of it.
          #: (Integer t) -> fact?
          def derived(t)
            a, b = @terms.operands[t]
            case @terms.ops[t]
            when :const then Facts.number(@terms.data[t])
            when :leaf, :load then nil
            when :icmp then compare(@terms.data[t], a, b)
            when :band then anded(known(a), known(b), @terms.number(b))
            when :bor then ored(known(a), known(b))
            when :iadd, :sadd_overflow then sum(known(a), known(b), 1, @terms.data[t][0])
            when :isub, :ssub_overflow then sum(known(a), known(b), -1, @terms.data[t][0])
            when :select then selected(a, b, @terms.operands[t][2])
            when :uextend then extended(known(a), @terms.bits(a))
            when :ireduce then reduced(known(a), @terms.data[t][0])
            end
          end

          #: (fact? a, fact? b, Integer? mask) -> fact?
          def anded(a, b, mask)
            set = a && b ? a[0] & b[0] & LOW : 0
            clear = ((a ? a[1] : 0) | (b ? b[1] : 0)) & LOW
            x = a[2] if a
            y = b[2] if b
            return Facts.number(x & y) if x && y
            return NO if clear == LOW && (mask ? mask <= LOW : zero_above?(a) || zero_above?(b))

            # A word that is not zero, and that the mask keeps whole.
            whole = mask && a && a[0].anybits?(NONZERO) && mask >= HIGH && (LOW & ~mask & ~a[1]).zero?
            set |= NONZERO if whole || set.nonzero?
            [set, clear, nil] unless (set | clear).zero?
          end

          # Whether a word with these known bits is less than `NONZERO`.
          #: (fact? fact) -> bool
          def zero_above?(fact)
            value = fact[2] if fact
            !value.nil? && value <= LOW
          end

          #: (fact? a, fact? b) -> fact?
          def ored(a, b)
            x = a[2] if a
            y = b[2] if b
            return Facts.number(x | y) if x && y

            set = (a ? a[0] : 0) | (b ? b[0] : 0)
            clear = a && b ? a[1] & b[1] & LOW : 0
            [set, clear, nil] unless (set | clear).zero?
          end

          # The bits below the first one that is not known on both sides.
          #: (fact? a, fact? b, Integer sign, String type) -> fact?
          def sum(a, b, sign, type)
            return unless a && b

            low = (a[0] | a[1]) & (b[0] | b[1]) & LOW & Terms::MASK.fetch(type)
            low &= ~(low + 1)
            total = a[0] + sign * b[0]
            set = total & low
            [set | (set.zero? ? 0 : NONZERO), ~total & low, nil] unless low.zero?
          end

          #: (Integer cond, Integer a, Integer b) -> fact?
          def selected(cond, a, b)
            chosen = truth(cond)
            return known(chosen ? a : b) unless chosen.nil?

            one = known(a)
            other = known(b)
            return unless one && other

            one == other ? one : Facts.common(one, other)
          end

          # A word with the bits `bits` of an operand, and no other ones.
          #: (fact? fact, Integer bits) -> fact?
          def extended(fact, bits)
            clear = LOW & ~bits
            return fact if clear.zero? || fact&.at(2)

            fact ? [fact[0], fact[1] | clear, nil] : [0, clear, nil]
          end

          #: (fact? fact, String? type) -> fact?
          def reduced(fact, type)
            return unless fact

            mask = Terms::MASK.fetch(type)
            value = fact[2]
            return Facts.number(value & mask) if value

            set = fact[0] & mask
            clear = fact[1] & mask
            [set | (set.zero? ? 0 : NONZERO), clear, nil] unless (set | clear).zero?
          end

          # The result of `a cond b`, or nil.
          #: (String cond, Integer a, Integer b) -> fact?
          def compare(cond, a, b)
            return answer(%w[eq ule uge sle sge].include?(cond)) if a == b

            one = known(a) or return
            other = known(b) or return
            case cond
            when "eq", "ne" then equal(one, other, cond)
            when "ugt" then above(one, other[2])
            when "ule" then opposite(above(one, other[2]))
            end
          end

          #: (fact one, fact other, String cond) -> fact?
          def equal(one, other, cond)
            if one[2] && other[2] then answer((one[2] == other[2]) == (cond == "eq"))
            elsif one[0].anybits?(other[1]) || one[1].anybits?(other[0]) then answer(cond == "ne")
            end
          end

          # Whether a word with the known bits `fact` is above `n`.
          #: (fact fact, Integer? n) -> fact?
          def above(fact, n)
            return unless n
            value = fact[2]
            return answer(value > n) if value

            least = fact[0] & LOW
            # A word that is not zero has at least the lowest bit that it can
            # have.
            least = ~fact[1] & (fact[1] + 1) if least.zero? && fact[0].anybits?(NONZERO)
            YES if least > n
          end

          #: (fact? fact) -> fact?
          def opposite(fact) = fact && answer(fact.equal?(NO))

          #: (bool truth) -> fact
          def answer(truth) = truth ? YES : NO
        end

        # What each branch shows on a fast way: the terms with their facts, the
        # regions that something wrote before it, and its block.
        class Shown
          attr_reader :list #: Array[[Integer, fact, Integer, String]]
          # The block that the walk is in.
          attr_accessor :place #: String

          #: () -> void
          def initialize
            @list = []
          end

          #: (Integer t, fact fact, Integer written) -> void
          def add(t, fact, written) = @list << [t, fact, written, @place]
        end
      end
    end
  end
end
