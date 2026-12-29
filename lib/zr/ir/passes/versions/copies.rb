# frozen_string_literal: true

require_relative "../../variables"
require_relative "../renaming"
require_relative "walk"

module Zr
  module IR
    module Passes
      class Versions
        # Writes the versions of `Versions` into the function. The first
        # version of a block is the block itself, and each other one a copy.
        # A value of a block with copies has a name in each of them, and a
        # block parameter where two of them meet (`Variables`).
        class Copies
          # @rbs @f: Function
          # @rbs @terms: Terms
          # @rbs @loops: Array[Array[String]]
          # @rbs @rename: Hash[String, String]
          # The versions of each block, the fast one first.
          # @rbs @versions: Hash[String, Array[Version]]
          # The block that makes each value, for the blocks with more than one
          # version, and the values of each such block.
          # @rbs @home: Hash[String, String]
          # @rbs @made_in: Hash[String, Array[String]]
          # The names that the values of a version have in its copy, and the
          # block of each version.
          # @rbs @names: Hash[Version, Hash[String, String]]
          # @rbs @blocks: Hash[Version, Block]
          # The number of each value that a block with another home reads.
          # @rbs @numbers: Hash[String, Integer]

          include Renaming

          # A value that costs nothing to make again where it is read.
          AGAIN = %i[iconst symbol_value stack_addr func_addr].freeze

          # `start` is the version of the entry block. `loops` has the blocks
          # of each loop whose two versions stay side by side.
          #: (Function f, Terms terms, Version start, Array[Array[String]] loops) -> void
          def initialize(f, terms, start, loops)
            @f = f
            @terms = terms
            @loops = loops
            @rename = {}
            @versions = {}
            @home = {}
            @made_in = {}
            @numbers = {}
            @names = {} #: Hash[Version, Hash[String, String]]
                     .compare_by_identity
            @blocks = {} #: Hash[Version, Block]
                      .compare_by_identity
            reach(start)
          end

          #: () -> Function
          def run
            return @f if @versions.each_value.all? { |list| list.size == 1 && list[0].out.none?(&:nil?) && list[0].known.empty? }

            find_places
            @versions.each_value { |list| list.each_with_index { |v, n| name(v, n.zero?) } }
            order = laid_out
            @versions.each_value { |list| list.reverse_each { |v| write(v) } }
            @f.blocks.replace(order)
            @f.changed!(:cfg)
            join
            @f
          end

          private

          # Finds the versions that the entry reaches. The fast ones of a block
          # come first.
          #: (Version start) -> void
          def reach(start)
            seen = {} #: Hash[Version, bool]
                   .compare_by_identity
            seen[start] = true
            work = [start]
            while (v = work.pop)
              (@versions[v.block.name] ||= []) << v
              v.out.each do |to|
                next if to.nil? || seen.key?(to)

                seen[to] = true
                work << to
              end
            end
            @versions.each_value { |list| list.sort_by! { |v| v.kind == :fast ? 0 : 1 } }
          end

          # Fills `@home` and `@made_in`.
          #: () -> void
          def find_places
            @versions.each do |name, list|
              next if list.size == 1

              b = list[0].block
              @made_in[name] = b.params.map(&:first) + b.insts.flat_map(&:results)
              @made_in[name].each { |v| @home[v] = name }
            end
          end

          # Gives `version` its block, and its values their names there.
          #: (Version version, bool first) -> void
          def name(version, first)
            b = version.block
            @names[version] = names = {} #: Hash[String, String]
            return @blocks[version] = b if first

            copy = @blocks[version] = @f.unplaced_block
            copy.cold = b.cold
            copy.rejoined = !b.cold
            b.params.each { |v, type| copy.params << [names[v] = @f.value, type] }
            b.insts.each { |i| i.results.each { |v| names[v] = @f.value } }
          end

          # The blocks in their new order. The first versions keep their
          # places. The general version of a loop comes just after the fast
          # one, and the other copies come last.
          #: () -> Array[Block]
          def laid_out
            home = {} #: Hash[String, Integer]
            @loops.each_with_index { |body, n| body.each { |name| home[name] = n } }
            copies = Array.new(@loops.size) { [] } #: Array[Array[Block]]
            rest = [] #: Array[Block]
            last = [] #: Array[Block]
            @f.blocks.each do |b|
              list = @versions[b.name] or next
              n = home[b.name]
              last[n] = b if n && !b.cold
              list.drop(1).each { |v| (n ? copies.fetch(n) : rest) << @blocks.fetch(v) }
            end
            after = {} #: Hash[Block, Array[Block]]
                    .compare_by_identity
            last.each_with_index { |b, n| b ? after[b] = copies.fetch(n) : rest.concat(copies.fetch(n)) }
            copies.drop(last.size).each { |blocks| rest.concat(blocks) }
            order = [] #: Array[Block]
            @f.blocks.each do |b|
              order << b if @versions.key?(b.name)
              order.concat(after.fetch(b)) if after.key?(b)
            end
            order.concat(rest)
          end

          # Writes the instructions of `version` into its block, without what
          # is decided there.
          #: (Version version) -> void
          def write(version)
            names = @names.fetch(version)
            b = @blocks.fetch(version)
            first = b.equal?(version.block)
            insts = version.block.insts.map { |i| i.targets ? branch(version, i, names) : instruction(version, i, names, first) }
            b.insts.replace(insts)
          end

          # The instruction `i` in `version`. The first version keeps the ones
          # that do not change.
          #: (Version version, Inst i, Hash[String, String] names, bool first) -> Inst
          def instruction(version, i, names, first)
            result = i.results[0]
            return i if first && !version.known.key?(result) && !version.narrowed.key?(result)

            if (number = version.known[result])
              return Inst.new(:iconst, type: "i8", args: [number], results: [names.fetch(result, result)])
            end

            args = version.narrowed[result] || i.args
            Inst.new(i.op, type: i.type, results: i.results.map { |v| names.fetch(v, v) }, cond: i.cond, callee: i.callee,
                           args: args.map { |a| names.fetch(a, a) }, offset: i.offset, flags: i.flags, region: i.region)
          end

          # The last branch `i` of `version`, to the versions that it goes to.
          #: (Version version, Inst i, Hash[String, String] names) -> Inst
          def branch(version, i, names)
            targets = [] #: Array[[String, Array[String]]]
            version.out.each_with_index do |to, k|
              targets << [@blocks.fetch(to).name, i.targets[k][1].map { |a| names.fetch(a, a) }] if to
            end
            return Inst.new(:jump, targets: targets) if targets.size < i.targets.size

            args = version.condition ? [version.condition] : i.args
            Inst.new(i.op, args: args.map { |a| names.fetch(a, a) }, targets: targets, flags: i.flags)
          end

          # Gives each read of a value of another block the version of it that
          # comes there.
          #: () -> void
          def join
            asked = {} #: Hash[String, Integer]
            each_version do |version, b|
              mask = 0
              made = {} #: Hash[String, String]
              before = [] #: Array[Inst]
              reads(b, version.block.name) do |v|
                next made[v] if made.key?(v)

                if (again = remade(v, before))
                  made[v] = again
                else
                  mask |= 1 << (@numbers[v] ||= @numbers.size)
                  nil
                end
              end
              b.insts.unshift(*before)
              asked[b.name] = mask unless mask.zero?
            end
            return if @numbers.empty?

            set = {} #: Hash[String, Integer]
            values = {} #: Hash[String, Array[[Integer, String]]]
            each_version do |version, b|
              names = @names.fetch(version)
              found = [] #: Array[[Integer, String]]
              @made_in[version.block.name]&.each { |v| (n = @numbers[v]) && found << [n, names.fetch(v, v)] }
              next if found.empty?

              values[b.name] = found
              set[b.name] = found.sum { |n, _| 1 << n }
            end
            place(asked, set, values, @numbers.keys.map { |v| @terms.types[v] || raise("#{@f.name}: no type for #{v}") })
          end

          #: (Hash[String, Integer] asked, Hash[String, Integer] set, Hash[String, Array[[Integer, String]]] values, Array[String] types) -> void
          def place(asked, set, values, types)
            home = {} #: Hash[String, String]
            each_version { |version, b| home[b.name] = version.block.name }
            variables = Variables.new(@f, asked, set, @rename, types)
            variables.walk(@numbers.size) do |b, current|
              if asked.key?(b.name)
                reads(b, home.fetch(b.name)) do |v|
                  current[@numbers.fetch(v)] or raise "#{@f.name}: #{b.name} reads #{v}, which has no value there"
                end
              end
              values[b.name]&.each { |n, name| variables.set(n, name) }
            end
            variables.settle
            variables.drop_trivial
            variables.apply
            rename_uses unless @rename.empty?
          end

          # Yields each value that `b`, a version of the block `name`, reads
          # from another block that has versions. A result other than nil takes
          # its place.
          #: (Block b, String name) { (String) -> String? } -> void
          def reads(b, name, &)
            b.insts.each do |i|
              i.args = other(i.args, name, &)
              i.targets&.each { |target| target[1] = other(target[1], name, &) }
            end
          end

          # `args`, or a copy with what the block gives in place of some. Two
          # instructions can share one Array.
          #: (Array[untyped] args, String name) { (String) -> String? } -> Array[untyped]
          def other(args, name)
            made = args
            args.each_index do |k|
              home = @home[args[k]]
              next if home.nil? || home == name

              to = yield(args[k]) or next
              made = args.dup if made.equal?(args)
              made[k] = to
            end
            made
          end

          # Makes the constant or address `v` again, at the end of `into`. Nil
          # when `v` is no such value.
          #: (String v, Array[Inst] into) -> String?
          def remade(v, into)
            i = @terms.maker(v) or return
            args = i.args
            if i.op == :iadd
              return unless args.all? { |a| again?(a) }

              args = args.map { |a| @home.key?(a) ? remade(a, into) : a }
            elsif !AGAIN.include?(i.op) then return
            end
            copy = @f.value
            into << Inst.new(i.op, type: i.type, args: args.dup, results: [copy])
            copy
          end

          #: (String v) -> bool
          def again?(v)
            i = @terms.maker(v) or return false
            AGAIN.include?(i.op) || (i.op == :iadd && i.args.all? { |a| again?(a) })
          end

          #: () { (Version, Block) -> void } -> void
          def each_version = @blocks.each { |version, b| yield version, b }
        end
      end
    end
  end
end
