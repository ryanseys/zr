# frozen_string_literal: true

require_relative "grid"
require_relative "groups"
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
      # reads and writes, for each point where the value is live. Bits say
      # at which points each register is taken (`Grid`), so two values share
      # a register when they are not live at the same point, also when one
      # lives in a gap of the other.
      #
      # Values that a move connects, such as an argument of a jump and the
      # block's parameter, take one register together when they are not live
      # at the same point (`Groups`). The moves that run most come first. A
      # group that gets no register comes apart, and its values ask one by
      # one.
      #
      # A group first asks for the register that saves a move: the one of a
      # value that it goes to or comes from, the argument register of a call
      # that reads it, the register that it arrives in, or the one of the
      # function's result.
      #
      # A value that lives across a call needs a callee-saved register,
      # which the frame saves and restores. There is one exception: when
      # each such call is on a slow path, a caller-saved register will do,
      # and the backend saves it around these calls (`Plan#saves`). So a slow
      # path costs the common path nothing.
      #
      # The f64 values take float registers first, in a run of their own
      # (`Planner#give_registers`). The ones that get none, as those that
      # live across a call, then ask for a general register with all others.
      class Regalloc
        # @rbs @f: IR::Function
        # @rbs @pools: Pools
        # @rbs @ranges: Ranges
        # @rbs @types: Hash[String, String?]
        # @rbs @registers: Array[register]
        # @rbs @saved: Integer
        # @rbs @grid: Grid
        # @rbs @taken: Array[Array[Integer]]
        # @rbs @opened: Array[bool]
        # @rbs @groups: Groups
        # @rbs @pairs: Array[untyped]
        # @rbs @wishes: Array[Array[untyped]?]
        # @rbs @fixed: Hash[register, Integer]
        # @rbs @asked: Hash[Integer, Integer?]
        # @rbs @given: Array[Integer?]

        # `registers` is `{ value => register }`. `saves` gives, for a call,
        # the values whose registers the backend saves before it and restores
        # after it.
        # @rbs skip -- in sig/zr/backend/native/regalloc.rbs
        Plan = Data.define(:registers, :saves)

        # The instructions that write over their first operand on a machine
        # with two-address operations.
        TWO_ADDRESS = (IR::Inst::BINOPS + IR::Inst::PAIRS + IR::Inst::FBINOPS + %i[fneg fabs] - %i[udiv sdiv urem srem]).freeze #: Array[IR::op]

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
          @grid = Grid.new(function)
          @taken = Array.new(@registers.size) { @grid.words }
          @opened = Array.new(@saved, opened)
          @groups = Groups.new(ranges, @grid)
          @pairs = []
          @wishes = []
          @asked = {}
          @given = []
        end

        #: () -> Plan
        def plan
          wish
          @groups.join(@pairs)
          reserve unless @pools.clobbers.empty?
          share
          names = @ranges.names
          registers = {} #: Hash[String, register]
          @given.each_with_index { |r, v| registers[names[v]] = @registers[r] if r }
          Plan.new(registers, saves)
        end

        private

        # Gives the groups their registers in the order of their worth. The
        # values of a group that gets none have a turn of their own.
        #: () -> void
        def share
          queue = @groups.leaders.map { |v| -rank(v) }.sort!
          at = 0
          while (key = queue[at])
            at += 1
            next if give(v = ranked(key))

            @asked.delete(v)
            @groups.part(v).map { |w| -rank(w) }.sort.each do |k|
              # A value that is worth more than its group has its turn now.
              if k < key then give(ranked(k))
              else queue.insert(queue.bsearch_index { |other| other > k } || queue.size, k)
              end
            end
          end
        end

        # The group with the rank `-key`.
        #: (Integer key) -> Integer
        def ranked(key)
          count = @ranges.weights.size
          count - 1 - (-key % count)
        end

        # The worth of a group. One that lives across a call comes first,
        # because it can use fewer registers. The key is one Integer, with the
        # number of the group last: Ruby's sort is not stable, and the same
        # function must give the same code.
        #: (Integer v) -> Integer
        def rank(v)
          count = @ranges.weights.size
          weight = @groups.weight(v)
          worth = @ranges.hot[v] ? (weight * 256.0) + (1 << 40) : weight * 4096.0 / @groups.size(v)
          (worth.to_i * count) + (count - 1 - v)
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
              when :call
                pass(i.args, runs)
                answer(i.results[0], runs)
              when :return then answer(i.args[0], runs)
              when :call_indirect
                pass(i.args.drop(1), runs)
                answer(i.results[0], runs)
                if (r = @fixed[@pools.pointer]) && (v = numbers.fetch(i.args[0], nil))
                  (@wishes[v] ||= []).push(r, runs)
                end
              when :ffma
                i.args.each { |a| pair(numbers, i.results[0], a, runs) } if @pools.two_address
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

        # The register that the group of `v` asks for most, or nil when it
        # asks only for the registers of other groups. A group that lives
        # across a call cannot use the registers of a call.
        #: (Integer v) -> Integer?
        def asked(v)
          v = @groups.leader(v)
          @asked.fetch(v) { @asked[v] = @ranges.hot[v] ? nil : fixed(v) }
        end

        #: (Integer v) -> Integer?
        def fixed(v)
          best = nil #: Integer?
          most = 0.0
          @groups.members(v).each do |m|
            wishes = @wishes[m] or next
            k = 0
            while k < wishes.size
              w = wishes[k]
              best, most = -1 - w, wishes[k + 1] if w.negative? && wishes[k + 1] > most
              k += 2
            end
          end
          best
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
                Grid.take(@taken[-1 - @fixed.fetch(r)], @grid.cells([n, (2 * at) + 1, (2 * at) + 2]))
              end
            end
          end
        end

        # The arguments of a call, or the parameters of the function, are in
        # the argument registers in order: those of the kind of these pools.
        #: (Array[String] args, Float runs) -> void
        def pass(args, runs)
          n = 0
          args.each do |a|
            next if (@types[a] == "f64") != @pools.float?

            r = @fixed[@pools.args[n]]
            n += 1
            v = @ranges.numbers.fetch(a, nil)
            (@wishes[v] ||= []).push(r, runs) if r && v
          end
        end

        # The result of a call, or of the function, is in one register.
        #: (String? value, Float runs) -> void
        def answer(value, runs)
          return if value.nil? || (@types[value] == "f64") != @pools.float?

          r = @fixed[@pools.result]
          v = @ranges.numbers.fetch(value, nil)
          (@wishes[v] ||= []).push(r, runs) if r && v
        end

        #: (Hash[String, Integer] numbers, String a, untyped b, Float runs) -> void
        def pair(numbers, a, b, runs)
          v = numbers.fetch(a, nil) or return
          w = numbers.fetch(b, nil) or return
          return if v == w

          @pairs.push(v, w, runs)
          (@wishes[v] ||= []).push(w, runs)
          (@wishes[w] ||= []).push(v, runs)
        end

        # --- registers ----------------------------------------------------

        # Gives the group `v` a register that is free at each point where it
        # is live. Returns it, or nil when there is none.
        #: (Integer v) -> Integer?
        def give(v)
          cells = @groups.cells(v)
          r = wished(v, cells) || first_free(v, cells) or return
          @groups.members(v).each { |m| @given[m] = r }
          @opened[r] = true if r < @saved
          Grid.take(@taken[r], cells)
          r
        end

        # The register with the most weight among the wishes that `v` can use.
        # A group that `v` wants to share with and that has no register yet
        # counts with the register that it asks for itself.
        #: (Integer v, Array[Integer] cells) -> Integer?
        def wished(v, cells)
          tally = {} #: Hash[Integer, untyped]
          @groups.members(v).each do |m|
            wishes = @wishes[m] or next
            k = 0
            while k < wishes.size
              w = wishes[k]
              r = w.negative? ? -1 - w : @given[w] || asked(w)
              tally[r] = (tally[r] || 0.0) + wishes[k + 1] if r
              k += 2
            end
          end
          until tally.empty?
            r, = tally.max_by { |_, weight| weight } #: [Integer, Float]
            return r if allowed?(v, r) && Grid.free?(@taken[r], cells)

            tally.delete(r)
          end
          nil
        end

        # Whether the group `v` can be in register `r`.
        #: (Integer v, Integer r) -> bool
        def allowed?(v, r)
          return !@ranges.hot[v] if r >= @saved

          @opened[r] || @ranges.hot[v] || @groups.weight(v) > @pools.open_cost
        end

        # The first free register in the order that costs least: a group
        # that lives across a slow path takes a callee-saved register that
        # the frame saves anyway, and any other one leaves those for it. A
        # callee-saved register that nothing uses yet comes last.
        #: (Integer v, Array[Integer] cells) -> Integer?
        def first_free(v, cells)
          across = @ranges.hot[v] || @groups.cold?(v)
          (r = opened(cells)) && (return r) if across
          unless @ranges.hot[v]
            r = @saved
            while r < @registers.size
              return r if Grid.free?(@taken[r], cells)

              r += 1
            end
            (r = opened(cells)) && (return r) unless across
            return if @groups.weight(v) <= @pools.open_cost
          end
          (0...@saved).find { |n| !@opened[n] && Grid.free?(@taken[n], cells) }
        end

        #: (Array[Integer] cells) -> Integer?
        def opened(cells) = (0...@saved).find { |n| @opened[n] && Grid.free?(@taken[n], cells) }

        # `{ call => [value, ...] }`: the values in caller-saved registers
        # that are live across the call. Each such call is on a slow path.
        #: () -> Hash[IR::Inst, Array[String]]
        def saves
          saves = {} #: Hash[IR::Inst, Array[String]]
                  .compare_by_identity
          @given.each_with_index do |r, v|
            next if r.nil? || r < @saved || !@ranges.cold[v]

            @ranges.across(v) { |i| (saves[i] ||= []) << @ranges.names[v] }
          end
          saves
        end
      end
    end
  end
end
