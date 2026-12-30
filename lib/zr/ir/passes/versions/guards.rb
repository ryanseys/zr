# frozen_string_literal: true

require_relative "walk"
require_relative "ways"

module Zr
  module IR
    module Passes
      class Versions
        # Finds the loops that get a steady version, and puts the test of what
        # it needs in front of each of them.
        #
        # The tests on the fast ways through the body show what an iteration
        # wants to know. What of it still holds when the iteration ends holds
        # in each later one, so one test before the loop is enough. When that
        # test fails, and after each slow path, the loop goes on in its general
        # version, and the next iteration tests again.
        #
        # `Guards` writes only the test. `Versions` then follows both ways.
        class Guards
          # @rbs @f: Function
          # @rbs @terms: Terms
          # @rbs @ways: Ways
          # @rbs @frequency: Frequency
          # What `plan` has of its loop: the walk through the body, the header
          # and the terms of its parameters, and the arguments and the facts
          # at each end of an iteration.
          # @rbs @walk: Walk
          # @rbs @header: Block
          # @rbs @params: Hash[Integer, bool]
          # @rbs @ends: Array[[Array[String], Facts]]

          include Regions

          # A loop with a steady version. `enter`: the block that goes to it.
          # `back`: the block that each iteration goes back to, which starts the
          # tests. `facts`: what they show.
          # @rbs skip
          Guarded = Data.define(:enter, :back, :facts)
          # What the search found for the loop that starts at the block
          # `header`.
          # @rbs skip
          Plan = Struct.new(:header, :facts, :loads)

          # A loop with more instructions on its fast ways gets no version.
          MOST = 1500
          # The new instructions that one compare less is worth.
          PAYS = 40
          # An iteration has no more instructions than this for each compare
          # that it no longer does.
          SHARE = 32
          # No more tests than this for one loop.
          TESTS = 24
          # Each cell of the heap has this many bytes after it that a load can
          # read, whatever the cell is.
          ROOM = 64
          # The operations that a test can do again.
          AGAIN = (%i[icmp uextend sextend ireduce symbol_value stack_addr] + Inst::BINOPS - %i[udiv sdiv urem srem]).to_h { |op| [op, true] }.freeze

          #: (Function f, Terms terms, Frequency frequency) -> void
          def initialize(f, terms, frequency)
            @f = f
            @terms = terms
            @frequency = frequency
            @ways = Ways.new(f, frequency)
          end

          # `{ header => the guarded loop }`.
          #: () -> Hash[String, Guarded]
          def run
            loops = @f.analysis.loops
            headers = loops.map(&:header)
            at = {} #: Hash[String, Integer]
            @f.analysis.rpo.each_with_index { |b, n| at[b.name] = n }
            plans = loops.filter_map do |l|
              next if @frequency.cold?(l.header) || headers.any? { |h| h != l.header && l.include?(h) }

              plan(l, l.body.sort_by { |name| at.fetch(name) }.map { |name| @f.block_named(name) })
            end
            return {} if plans.empty?

            preds = @f.analysis.preds
            guarded = plans.to_h { |plan| [plan.header, write(plan, preds.fetch(plan.header).uniq)] }
            @f.changed!(:cfg)
            guarded
          end

          private

          # What the loop `l` with the blocks `body` needs, or nil when a
          # steady version is not worth its size.
          #: (Analysis::Loop l, Array[Block] body) -> Plan?
          def plan(l, body)
            @walk = Walk.new(@f, @terms, @ways.slow(body, l.header))
            @header = body.fetch(0)
            @params = @header.params.to_h { |v, _| [@terms.leaf(v), true] }
            shown = Shown.new
            follow(l, body, shown: shown)
            return if @ends.empty?

            facts = steady(l, body, wanted(l, shown.list)) or return
            # A way that no steady iteration takes asks for nothing.
            asked = {} #: Hash[Integer, bool]
            shown.list.each { |t, _, _, name| asked[t] = true if @walk.gains.key?(name) }
            facts = steady(l, body, facts.select { |t, _| asked.key?(t) }) or return
            blocks = body.select { |b| @walk.gains.key?(b.name) }
            Plan.new(l.header, facts, early(l, blocks, facts)) if pays?(blocks)
          end

          # Whether the compares that the iterations no longer do are worth the
          # second version of `blocks`: for its size, and for the time that an
          # iteration takes.
          #: (Array[Block] blocks) -> bool
          def pays?(blocks)
            size = less = 0
            all = saved = 0.0
            blocks.each do |b|
              runs = @frequency.of(b.name)
              gain = @walk.gains.fetch(b.name)
              size += b.insts.size
              less += gain
              all += runs * b.insts.size
              saved += runs * gain
            end
            size <= MOST && size <= PAYS * less && all <= SHARE * saved
          end

          # Walks the fast ways of an iteration that starts with `facts`.
          # `@ends` gets the arguments and the facts at each of its ends.
          #: (Analysis::Loop l, Array[Block] body, ?Hash[Integer, fact] facts, ?shown: Shown?) -> void
          def follow(l, body, facts = {}, shown: nil)
            @ends = []
            start = Facts.new(@terms, shown: shown)
            facts.each { |t, fact| start.hold(t, fact) }
            both = {} #: Hash[String, bool]
            @walk.run(body, [[l.header, :fast, start]], both, general: false) do |from, k, here|
              to, args = from.block.insts.last.targets[k]
              @ends << [args, here] if to == l.header
              nil
            end
          end

          # The facts that the tests of the first walk showed on each fast way,
          # about what is there at the start of the iteration. What only some
          # of the ways test is not in it: a way that never runs can ask for
          # what never holds (a call site there has no method yet), and the
          # loop would never start its steady version.
          #: (Analysis::Loop l, Array[[Integer, fact, Integer, String]] shown) -> Hash[Integer, fact]
          def wanted(l, shown)
            found = {} #: Hash[Integer, fact]
            shown.each do |t, fact, written|
              next if @terms.regions[t].anybits?(written) || @terms.leaves(t).any? { |leaf| made_inside?(l, leaf) }

              held = found[t]
              found[t] = held ? [held[0] | fact[0], held[1] | fact[1], held[2] || fact[2]] : fact
            end
            found.transform_values { |fact| agreed(fact) }.select { |t, sure| sure && always?(t, sure) } #: Hash[Integer, fact]
          end

          # Whether `fact` about `t` holds at each end of the iteration.
          #: (Integer t, fact fact) -> bool
          def always?(t, fact)
            @ends.all? { |_, here| (held = here.known(t)) && Facts.implies?(held, fact) }
          end

          # `fact` without the bits that one way of the iteration needs set and
          # another one clear. Nothing is left of two numbers.
          #: (fact fact) -> fact?
          def agreed(fact)
            set, clear, number = fact
            both = set & clear
            return fact if both.zero?

            [set & ~both, clear & ~both, nil] if number.nil? && (set.anybits?(~both) || clear.anybits?(~both))
          end

          #: (Analysis::Loop l, Integer leaf) -> bool
          def made_inside?(l, leaf) = !@params.key?(leaf) && l.include?(@terms.home.fetch(@terms.data[leaf]))

          # The part of `facts` that holds at each end of an iteration that
          # starts with it, and that a test can show. Nil for nothing.
          #: (Analysis::Loop l, Array[Block] body, Hash[Integer, fact] facts) -> Hash[Integer, fact]?
          def steady(l, body, facts)
            loop do
              facts = testable(facts)
              return if facts.empty?

              follow(l, body, facts) # sorbet:ignore
              return if @ends.empty?

              kept = facts.each_with_object({}) do |(t, fact), list| #$ Hash[Integer, fact]
                part = fact #: fact?
                @ends.each { |args, here| part = still(t, part, args, here) if part }
                list[t] = part if part
              end
              return facts if kept == facts

              facts = kept
            end
          end

          # The part of `fact` about `t` that holds for the next iteration.
          #: (Integer t, fact fact, Array[String] args, Facts here) -> fact?
          def still(t, fact, args, here)
            map = {} #: Hash[Integer, Integer?]
            @header.params.each_with_index { |(v, _), k| map[@terms.leaf(v)] = here.term(args[k]) }
            next_one = @terms.replace(t, map) or return
            held = here.known(next_one) or return
            return fact if Facts.implies?(held, fact)

            Facts.common(held, fact) unless @terms.flags[t]
          end

          # The facts that code before the loop can test, without the ones that
          # follow from others. A test comes after those that it needs: the ones
          # of values, then the ones of words of the memory.
          #: (Hash[Integer, fact] facts) -> Hash[Integer, fact]
          def testable(facts)
            here = Facts.new(@terms)
            list = {} #: Hash[Integer, fact]
            facts.sort_by { |t, _| [@terms.regions[t].zero? ? 0 : 1, @terms.depth[t], t] }.each do |t, fact|
              next if list.size == TESTS || !again?(t, list)

              held = here.known(t)
              next if held && Facts.implies?(held, fact)

              here.hold(t, fact)
              list[t] = fact
            end
            list
          end

          # Whether code before the loop can calculate `t`, when the cells that
          # it reads are cells by `facts`.
          #: (Integer t, Hash[Integer, fact] facts) -> bool
          def again?(t, facts)
            case @terms.ops[t]
            when :leaf, :const then true
            when :load
              return true if @terms.data[t] == :gates

              type, offset, = @terms.data[t]
              readable?(@terms.operands[t][0], offset + Types::WIDTH.fetch(type), facts)
            else
              args = @terms.operands[t]
              # The type of a constant comes from the operand beside it.
              alone = !args.empty? && args.all? { |a| @terms.ops[a] == :const }
              AGAIN.key?(@terms.ops[t]) && !alone && args.all? { |a| again?(a, facts) }
            end
          end

          # Whether a load can read the `bytes` after the address `t`. A word
          # of the memory is no such address: the code read it after a test
          # that told what the object is, and a test before the loop can find
          # another object, with a number in that word.
          #: (Integer t, Integer bytes, Hash[Integer, fact] facts) -> bool
          def readable?(t, bytes, facts)
            return true if static?(t)

            fact = facts[t]
            bytes <= ROOM && !fact.nil? && cell?(fact) && @terms.regions[t].zero? && again?(t, facts)
          end

          # Whether a Value with `fact` is a cell: its low three bits are clear,
          # and it is not false.
          #: (fact fact) -> bool
          def cell?(fact) = (~fact[1] & 7).zero? && fact[0].anybits?(Facts::NONZERO)

          #: (Integer t) -> bool
          def static?(t)
            a, b = @terms.operands[t]
            case @terms.ops[t]
            when :symbol_value then true
            when :iadd then static?(a) && !@terms.number(b).nil?
            else false
            end
          end

          # The loads of the steady version from cells that no iteration
          # changes, as `[type, address, offset, region]`. The code before the
          # loop does them too, so that `LICM` knows that it can.
          #: (Analysis::Loop l, Array[Block] blocks, Hash[Integer, fact] facts) -> Array[untyped]
          def early(l, blocks, facts)
            written = @ends.reduce(0) { |bits, (_, here)| bits | here.written }
            found = {} #: Hash[untyped, bool]
            blocks.each do |b|
              b.insts.each do |i|
                next unless i.op == :load && i.region && !Effects.bit(i.region).anybits?(written)

                t = @terms.leaf(i.args[0])
                next unless !l.include?(@terms.home.fetch(i.args[0])) && (fact = facts[t]) && cell?(fact)

                found[[i.type, i.args[0], i.offset, i.region]] = true if i.offset + Types::WIDTH.fetch(i.type) <= ROOM
              end
            end
            found.keys
          end

          # Writes the tests of `plan` before its loop, and sends each way to the
          # header there.
          #: (Plan plan, Array[String] preds) -> Guarded
          def write(plan, preds)
            header = @f.block_named(plan.header)
            first = @f.unplaced_block
            enter = @f.unplaced_block
            leave = @f.unplaced_block
            types = {} #: Hash[String, String]
            header.params.each do |_, type|
              v = @f.value
              first.params << [v, type]
              types[v] = type
            end
            args = first.params.map(&:first)
            [enter, leave].each { |b| b.insts << Inst.new(:jump, targets: [[header.name, args.dup]]) }
            preds.each do |name|
              last = @f.block_named(name).insts.last
              last.targets = last.targets.map { |to, passed| to == header.name ? [first.name, passed] : [to, passed] }
            end
            tests = Tests.new(@f, @terms, header.params.each_with_index.to_h { |(v, _), k| [@terms.leaf(v), args[k]] }, types)
            blocks = tests.write(plan.facts, first, enter, leave)
            plan.loads.each do |type, addr, offset, region|
              load = Inst.new(:load, type: type, results: [v = @f.value], args: [addr], offset: offset, flags: Inst::ACCESS, region: region)
              types[v] = type
              enter.insts.insert(-2, load)
            end
            blocks << enter << leave
            blocks.each { |b| @terms.add(b, types) }
            @f.place_before({ header.name => blocks })
            Guarded.new(enter.name, first.name, plan.facts)
          end
        end

        # Writes the test of some facts as a chain of blocks.
        class Tests
          # @rbs @f: Function
          # @rbs @terms: Terms
          # @rbs @made: Hash[Integer, String]
          # @rbs @types: Hash[String, String]
          # @rbs @insts: Array[Inst]

          # A small Integer: the fact of its tag.
          SMALL = [1 | Facts::NONZERO, 0, nil].freeze
          # The operations that name their type.
          OWN = %i[iconst load uextend sextend ireduce symbol_value stack_addr gates].to_h { |op| [op, true] }.freeze

          # `made`: the values that stand for some leaves. `types` gets the
          # type of each new value.
          #: (Function f, Terms terms, Hash[Integer, String] made, Hash[String, String] types) -> void
          def initialize(f, terms, made, types)
            @f = f
            @terms = terms
            @made = made
            @types = types
          end

          # Fills `first`, and the blocks after it that this returns with it. A
          # way on which all `facts` hold goes to `enter`, and any other to
          # `leave`.
          #: (Hash[Integer, fact] facts, Block first, Block enter, Block leave) -> Array[Block]
          def write(facts, first, enter, leave)
            small, others = facts.partition { |t, fact| fact == SMALL && @terms.leaves(t) == [t] && type(t) == "i64" }
            tests = small.empty? ? [] : [-> { small(small.map(&:first)) }] #: Array[^() -> String]
            others.each { |t, fact| tests.concat(conditions(t, fact)) }
            blocks = [first]
            tests.each_with_index do |test, n|
              b = blocks.last
              @insts = b.insts
              condition = test.call
              to = n + 1 < tests.size ? @f.unplaced_block : enter
              blocks << to if n + 1 < tests.size
              b.insts << Inst.new(:brif, args: [condition], targets: [[to.name, []], [leave.name, []]])
            end
            blocks
          end

          private

          # The type of the leaf `t`.
          #: (Integer t) -> String?
          def type(t) = @terms.types[@terms.data[t]]

          # Whether all of `list` are small Integers.
          #: (Array[Integer] list) -> String
          def small(list)
            bits = list.map { |t| value(t) }.reduce { |a, b| emit(:band, "i64", [a, b]) }
            emit(:icmp, "i8", [emit(:band, "i64", [bits, number(1)]), number(0)], "ne")
          end

          # The tests that show `fact` about `t`.
          #: (Integer t, fact fact) -> Array[^() -> String]
          def conditions(t, fact)
            set, clear, exact = fact
            return [-> { equal(t, exact) }] if exact

            low = (set | clear) & Facts::LOW
            bits = set & Facts::LOW
            list = [] #: Array[^() -> String]
            list << -> { masked(t, low, bits) } if low.nonzero?
            list << -> { compared("ne", t, 0) } if set.anybits?(Facts::NONZERO) && bits.zero?
            list
          end

          # Whether the bits `mask` of `t` are `bits`.
          #: (Integer t, Integer mask, Integer bits) -> String
          def masked(t, mask, bits)
            v = value(t)
            type = type_of(v)
            mask &= Terms::MASK.fetch(type)
            emit(:icmp, "i8", [emit(:band, type, [v, number(mask, type)]), number(bits, type)], "eq")
          end

          #: (String cond, Integer t, Integer n) -> String
          def compared(cond, t, n)
            v = value(t)
            emit(:icmp, "i8", [v, number(n, type_of(v))], cond)
          end

          #: (Integer t, Integer n) -> String
          def equal(t, n)
            n == 1 && @terms.flags[t] ? value(t) : compared("eq", t, n)
          end

          # The value of the term `t`.
          #: (Integer t) -> String
          def value(t)
            @made[t] ||=
              case @terms.ops[t]
              when :leaf then @terms.data[t]
              when :const then number(@terms.data[t])
              when :load then loaded(t)
              else again(t)
              end
          end

          #: (Integer t) -> String
          def loaded(t)
            return emit(:gates, "i64", []) if @terms.data[t] == :gates

            type, offset, region = @terms.data[t]
            addr = value(@terms.operands[t][0])
            v = emit(:load, type, [addr])
            i = @insts.last
            i.offset = offset
            i.flags = Inst::ACCESS
            i.region = region
            v
          end

          # The operation of `t` again. A constant has the type of the operand
          # beside it.
          #: (Integer t) -> String
          def again(t)
            op = @terms.ops[t] #: op
            data = @terms.data[t]
            args = @terms.operands[t]
            found = args.map { |a| @terms.ops[a] == :const ? nil : value(a) }
            type = found.compact.first&.then { |v| type_of(v) } || "i64"
            made = args.each_with_index.map { |a, k| found[k] || number(@terms.data[a], type) }
            return emit(:icmp, "i8", made, data) if op == :icmp

            emit(op, data[0], made + data.drop(1))
          end

          #: (String v) -> String
          def type_of(v) = @types[v] || @terms.types[v] || "i64"

          #: (Integer n, ?String type) -> String
          def number(n, type = "i64")
            bits = type == "i32" ? 32 : 64
            emit(:iconst, type, [n[bits - 1].zero? ? n : n - (1 << bits)])
          end

          #: (op op, String type, Array[untyped] args, ?String? cond) -> String
          def emit(op, type, args, cond = nil)
            v = @f.value
            @insts << Inst.new(op, type: OWN.key?(op) ? type : nil, results: [v], args: args, cond: cond)
            @types[v] = type
            v
          end
        end
      end
    end
  end
end
