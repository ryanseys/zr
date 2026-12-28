# frozen_string_literal: true

require_relative "pools"
require_relative "ranges"
require_relative "../../ir/inst"

module Zr
  module Backend
    module Native
      # Selects the register of each value. A value keeps one register for
      # all of its life, or it stays in its frame home, where each read
      # loads it. `Split` ran before, so few values live across a call.
      #
      # The values take registers in the order of their worth: the estimated
      # reads and writes, for each point where the value is live. For each
      # register, a mask for each block says at which points it is taken
      # (`Ranges`), so two values share a register when they are not live at
      # the same point, also when one lives in a gap of the other.
      #
      # A value first asks for the register that saves a move: the one of a
      # block parameter that it goes to or comes from, the argument register
      # of a call that reads it, or the register that it arrives in.
      #
      # A value that lives across a call needs a callee-saved register,
      # which the frame saves and restores. There is one exception: when
      # each such call is on a slow path, a caller-saved register will do,
      # and the backend saves it around these calls (`Plan#saves`). So a slow
      # path costs the common path nothing.
      class Regalloc
        # @rbs @f: IR::Function
        # @rbs @pools: Pools
        # @rbs @ranges: Ranges
        # @rbs @types: Hash[String, String?]
        # @rbs @registers: Array[register]
        # @rbs @saved: Integer
        # @rbs @taken: Array[Array[Integer?]]
        # @rbs @opened: Array[bool]
        # @rbs @wishes: Array[Array[untyped]?]
        # @rbs @given: Array[Integer?]

        # `registers` is `{ value => register }`. `saves` gives, for a call,
        # the values whose registers the backend saves before it and restores
        # after it.
        # @rbs skip -- in sig/zr/backend/native/regalloc.rbs
        Plan = Data.define(:registers, :saves)

        # The instructions that write over their first operand on a machine
        # with two-address operations.
        TWO_ADDRESS = (IR::Inst::BINOPS + IR::Inst::PAIRS - %i[udiv sdiv urem srem]).freeze #: Array[IR::op]

        # `skip` and `via` are for `Ranges`. `types` is `{ value => type }`.
        # `opened` is true when the frame saves every callee-saved register
        # anyway.
        # @rbs function: IR::Function
        # @rbs pools: Pools
        # @rbs frequency: IR::Frequency
        # @rbs types: Hash[String, String?]
        # @rbs skip: Set[String]?
        # @rbs via: Hash[String, String]?
        # @rbs opened: bool
        # @rbs return: Plan
        def self.of(function, pools, frequency, types:, skip: nil, via: nil, opened: false)
          new(function, pools, Ranges.new(function, frequency, skip: skip, via: via), types, opened).plan
        end

        #: (IR::Function function, Pools pools, Ranges ranges, Hash[String, String?] types, bool opened) -> void
        def initialize(function, pools, ranges, types, opened)
          @f = function
          @pools = pools
          @ranges = ranges
          @types = types
          @registers = pools.callee + pools.caller_saved
          @saved = pools.callee.size
          @taken = Array.new(@registers.size) { [] }
          @opened = Array.new(@saved, opened)
          @wishes = []
          @given = []
        end

        #: () -> Plan
        def plan
          wish
          reserve unless @pools.clobbers.empty?
          ranked.each { |v| give(v) }
          names = @ranges.names
          registers = {} #: Hash[String, register]
          @given.each_with_index { |r, v| registers[names[v]] = @registers[r] if r }
          Plan.new(registers, saves)
        end

        private

        # The values in the order that they take registers. A value that
        # lives across a call comes first, because it can use fewer registers.
        # The key is one Integer, with the number of the value last: Ruby's
        # sort is not stable, and the same function must give the same code.
        #: () -> Array[Integer]
        def ranked
          weights = @ranges.weights
          count = weights.size
          keys = @ranges.pieces.map.with_index do |pieces, v|
            size = 4
            k = 0
            while k < pieces.size
              size += pieces[k + 2] - pieces[k + 1] + 1
              k += 3
            end
            worth = @ranges.hot[v] ? (weights[v] * 256.0) + (1 << 40) : weights[v] * 4096.0 / size
            (worth.to_i * count) + (count - 1 - v)
          end
          (0...count).sort_by { |v| -keys[v] }
        end

        # --- wishes -------------------------------------------------------

        # Collects what each value asks for: `[wish, weight, ...]`. A wish is
        # the number of another value, to share its register, or `-1 - r` for
        # register r itself.
        #: () -> void
        def wish
          numbers = @ranges.numbers
          params = @f.blocks.to_h { |b| [b.name, b.params] }
          @fixed = @registers.each_with_index.to_h { |r, n| [r, -1 - n] }
          pass(@f.entry_block.params.map(&:first), 1.0)
          @f.blocks.each_with_index do |b, n|
            runs = @ranges.runs(n)
            b.insts.each do |i|
              case i.op
              when :call then pass(i.args, runs)
              when :call_indirect
                pass(i.args.drop(1), runs)
                if (r = @fixed[@pools.pointer]) && (v = numbers.fetch(i.args[0], nil))
                  (@wishes[v] ||= []).push(r, runs)
                end
              when :ireduce, :uextend, :sextend, :bitcast
                # With one register for both, a move is no instruction.
                pair(numbers, i.results[0], i.args[0], runs)
              else
                pair(numbers, i.results[0], i.args[0], runs) if @pools.two_address && TWO_ADDRESS.include?(i.op)
              end
              next unless (targets = i.targets)

              targets.each do |to, args|
                into = params.fetch(to)
                args.each_with_index { |a, k| pair(numbers, into[k][0], a, runs) }
              end
            end
          end
        end

        # Takes the registers that an instruction writes besides its result,
        # where it reads and where it writes.
        #: () -> void
        def reserve
          clobbers = @pools.clobbers
          @f.blocks.each_with_index do |b, n|
            b.insts.each_with_index do |i, at|
              registers = clobbers[i.op] or next
              registers.each do |r|
                taken = @taken.fetch(@registers.index(r))
                taken[n] = (taken[n] || 0) | (3 << ((2 * at) + 1))
              end
            end
          end
        end

        # The integer arguments of a call, or the parameters of the function,
        # are in the argument registers in order.
        #: (Array[String] args, Float runs) -> void
        def pass(args, runs)
          n = 0
          args.each do |a|
            next if @types[a] == "f64"

            r = @fixed[@pools.args[n]]
            n += 1
            v = @ranges.numbers.fetch(a, nil)
            (@wishes[v] ||= []).push(r, runs) if r && v
          end
        end

        #: (Hash[String, Integer] numbers, String a, untyped b, Float runs) -> void
        def pair(numbers, a, b, runs)
          v = numbers.fetch(a, nil) or return
          w = numbers.fetch(b, nil) or return
          return if v == w

          (@wishes[v] ||= []).push(w, runs)
          (@wishes[w] ||= []).push(v, runs)
        end

        # --- registers ----------------------------------------------------

        # Gives `v` a register that is free at each point where it is live,
        # when there is one.
        #: (Integer v) -> void
        def give(v)
          pieces = @ranges.pieces[v]
          blocks = [] #: Array[Integer]
          masks = [] #: Array[Integer]
          k = 0
          while k < pieces.size
            blocks << pieces[k]
            masks << (((2 << (pieces[k + 2] - pieces[k + 1])) - 1) << pieces[k + 1])
            k += 3
          end
          r = wished(v, blocks, masks) || first_free(v, blocks, masks) or return
          @given[v] = r
          @opened[r] = true if r < @saved
          taken = @taken[r]
          blocks.each_with_index { |b, n| taken[b] = (taken[b] || 0) | masks[n] }
        end

        # The register with the most weight among the wishes that `v` can use.
        #: (Integer v, Array[Integer] blocks, Array[Integer] masks) -> Integer?
        def wished(v, blocks, masks)
          wishes = @wishes[v] or return
          tally = {} #: Hash[Integer, Float]
          k = 0
          while k < wishes.size
            w = wishes[k]
            r = w.negative? ? -1 - w : @given[w]
            tally[r] = (tally[r] || 0.0) + wishes[k + 1] if r
            k += 2
          end
          until tally.empty?
            r, = tally.max_by { |_, weight| weight } #: [Integer, Float]
            return r if allowed?(v, r) && free?(r, blocks, masks)

            tally.delete(r)
          end
          nil
        end

        # Whether `v` can be in register `r`.
        #: (Integer v, Integer r) -> bool
        def allowed?(v, r)
          return !@ranges.hot[v] if r >= @saved

          @opened[r] || @ranges.hot[v] || @ranges.weights[v] > @pools.open_cost
        end

        # The first free register in the order that costs least: a value
        # that lives across a slow path takes a callee-saved register that
        # the frame saves anyway, and any other one leaves those for it. A
        # callee-saved register that nothing uses yet comes last.
        #: (Integer v, Array[Integer] blocks, Array[Integer] masks) -> Integer?
        def first_free(v, blocks, masks)
          across = @ranges.hot[v] || @ranges.cold[v]
          (r = opened(blocks, masks)) && (return r) if across
          unless @ranges.hot[v]
            r = @saved
            while r < @registers.size
              return r if free?(r, blocks, masks)

              r += 1
            end
            (r = opened(blocks, masks)) && (return r) unless across
            return if @ranges.weights[v] <= @pools.open_cost
          end
          (0...@saved).find { |n| !@opened[n] && free?(n, blocks, masks) }
        end

        #: (Array[Integer] blocks, Array[Integer] masks) -> Integer?
        def opened(blocks, masks) = (0...@saved).find { |n| @opened[n] && free?(n, blocks, masks) }

        #: (Integer r, Array[Integer] blocks, Array[Integer] masks) -> bool
        def free?(r, blocks, masks)
          taken = @taken[r]
          k = 0
          while k < blocks.size
            mask = taken[blocks[k]]
            return false if mask && mask.anybits?(masks[k])

            k += 1
          end
          true
        end

        # `{ call => [value, ...] }`: the values in caller-saved registers
        # that are live across the call. Each such call is on a slow path.
        #: () -> Hash[IR::Inst, Array[String]]
        def saves
          saves = {} #: Hash[IR::Inst, Array[String]]
                  .compare_by_identity
          @given.each_with_index do |r, v|
            next if r.nil? || r < @saved || !@ranges.cold[v]

            @ranges.pieces[v].each_slice(3) do |b, from, to|
              calls = @ranges.calls[b] or next
              calls.each_slice(2) { |at, i| (saves[i] ||= []) << @ranges.names[v] if from <= at && to > at }
            end
          end
          saves
        end
      end
    end
  end
end
