# frozen_string_literal: true

require_relative "function"

module Zr
  module IR
    # Makes the SSA form of a set of variables of a finished function: the
    # value of each variable at each point that asks for it, and the block
    # parameters where different values meet.
    #
    # A variable is a bit in a mask, so one pass over the blocks handles all
    # of them. The caller gives two masks for each block: `asked`, the
    # variables that it asks for before it sets them, and `set`, the ones
    # that it sets. A parameter goes on the iterated dominance frontier of
    # the settings, and only where the variable is asked for later.
    #
    # `walk` then visits the blocks in dominator order with the current
    # value of each variable. The caller reads and sets them there. A value
    # of nil is "not known": the caller sets nil where something else can
    # change the variable, and each variable starts with nil. A parameter
    # that gets nil from one edge is nil too.
    #
    # `settle` finds the parameters that are nil or get one value from all
    # edges, and `apply` adds the others to the function.
    class Variables
      # @rbs @f: Function
      # @rbs @asked: Hash[String, Integer]
      # @rbs @set: Hash[String, Integer]
      # @rbs @preds: Hash[String, Array[String]]
      # @rbs @idom: Hash[String, String?]
      # @rbs @order: Array[Block]
      # @rbs @cyclic: bool
      # @rbs @joins: Hash[String, Integer]?
      # @rbs @params: Hash[String, Hash[Integer, String]]
      # @rbs @passed: Hash[String, Hash[String, Array[String?]]]
      # @rbs @unknown: Hash[String, true]
      # @rbs @rename: Hash[String, String]
      # @rbs @types: Array[String]?
      # @rbs @current: Array[String?]
      # @rbs @undo: Array[[Integer, String?]]

      # As many bits as an Integer holds that is no object.
      WORD = (1 << 62) - 1

      # The numbers of the bits of `mask`, in rising order. It takes a
      # word at a time: a function with hundreds of variables has long
      # masks, and each step on a long Integer makes a new one.
      #: (Integer mask) -> Array[Integer]
      def self.bits(mask)
        found = [] #: Array[Integer]
        base = -1
        until mask.zero?
          word = mask & WORD
          until word.zero?
            found << (word & -word).bit_length + base
            word &= word - 1
          end
          mask >>= 62
          base += 62
        end
        found
      end

      # `rename` is the caller's map of a value to its replacement. The
      # parameters that `settle` drops go into it. `types` has the type of
      # each variable; without it, each is an i64.
      #: (Function f, Hash[String, Integer] asked, Hash[String, Integer] set, Hash[String, String] rename, ?Array[String]? types) -> void
      def initialize(f, asked, set, rename, types = nil)
        @f = f
        @asked = asked
        @set = set
        @rename = rename
        @types = types
        @preds = f.analysis.preds
        @idom = f.analysis.idom
        @order = f.analysis.rpo
        @cyclic = f.analysis.cyclic?
        @joins = nil
        @params = {}
        @passed = {}
        @unknown = {}
      end

      # `{ block => mask }`: the variables whose values meet at the start of
      # the block, of those that something asks for after it.
      #: () -> Hash[String, Integer]
      def joins = @joins ||= find_joins(live)

      # The same for all variables of `mask`, asked for or not. At any other
      # block, a variable has the value that it had at the end of the
      # immediate dominator.
      #: (Integer mask) -> Hash[String, Integer]
      def meets(mask) = find_joins(Hash.new(mask))

      # `{ block => mask }`: the variables that are asked for after the
      # block starts and before they are set.
      #: () -> Hash[String, Integer]
      def live
        live = {} #: Hash[String, Integer]
        order = @order.reverse
        loop do
          changed = false
          order.each do |b|
            name = b.name
            mask = 0
            b.insts.last.targets&.each { |to, _| mask |= live.fetch(to, 0) }
            mask = (mask & ~@set.fetch(name, 0)) | @asked.fetch(name, 0)
            next if live[name] == mask

            live[name] = mask
            changed = true
          end
          return live unless changed && @cyclic
        end
      end

      # Visits each block in dominator order, with the Array of the current
      # values. The caller changes a value with `set`.
      #: (Integer count) { (Block, Array[String?]) -> void } -> void
      def walk(count)
        @current = Array.new(count) #: Array[String?]
        blocks = {} #: Hash[String, Block]
        children = {} #: Hash[String, Array[String]]
        @order.each do |b|
          blocks[b.name] = b
          up = @idom[b.name]
          (children[up] ||= []) << b.name if up
        end
        work = [@f.entry_block.name] #: Array[untyped]
        while (item = work.pop)
          if item.is_a?(Array)
            item.reverse_each { |n, was| @current[n] = was }
            next
          end
          @undo = [] #: Array[[Integer, String?]]
          work << @undo
          Variables.bits(joins.fetch(item, 0)).each { |n| set(n, (@params[item] ||= {})[n] = @f.value) }
          b = blocks.fetch(item)
          yield b, @current
          b.insts.last.targets&.each do |name, _|
            mask = joins[name] or next
            into = @passed[name] ||= {}
            into[item] ||= Variables.bits(mask).map { |n| @current[n] }
          end
          kids = children[item]
          work.concat(kids.reverse) if kids
        end
      end

      # Sets the variable `n` to `value` for the rest of the block and the
      # blocks that it dominates.
      #: (Integer n, String? value) -> void
      def set(n, value)
        @undo << [n, @current[n]]
        @current[n] = value
      end

      # Whether `value`, which `walk` gave, is known after all: false for
      # nil and for a parameter that got nil.
      #: (String? value) -> bool
      def known?(value) = !value.nil? && !@unknown.key?(value)

      # Finds the parameters that are not known. The caller can then ask
      # `known?`, and complete its `rename`, before `drop_trivial`.
      #: () -> void
      def settle
        users = {} #: Hash[String, Array[String]]
        work = [] #: Array[String]
        each_param do |param, args|
          if args.include?(nil)
            @unknown[param] = true
            work << param
          else
            args.each { |a| (users[a] ||= []) << param if a }
          end
        end
        while (param = work.pop)
          users[param]&.each do |user|
            next if @unknown.key?(user)

            @unknown[user] = true
            work << user
          end
        end
      end

      # A known parameter that gets one value from all edges is that value.
      # When one goes, a parameter that it was passed to can go too.
      #: () -> void
      def drop_trivial
        args_of = {} #: Hash[String, Array[String]]
        users = {} #: Hash[String, Array[String]]
        each_param do |param, args|
          next if @unknown.key?(param)

          args_of[param] = known = args.compact
          known.each { |a| (users[resolve(a)] ||= []) << param }
        end
        work = args_of.keys.reverse
        while (param = work.pop)
          next if @rename.key?(param)

          only = nil #: String?
          same = args_of.fetch(param).all? do |a|
            v = resolve(a)
            next true if v == param || v == only

            only.nil? && (only = v)
          end
          next unless same && only

          @rename[param] = only
          next unless (moved = users.delete(param))

          (users[only] ||= []).concat(moved)
          work.concat(moved)
        end
      end

      # Adds the known parameters to their blocks, and the values to the
      # edges into them. Only a jump passes values, so another edge gets a
      # block of its own.
      #: () -> void
      def apply
        sides = {} #: Hash[String, Array[Block]]
        @params.each do |name, params|
          kept = params.each_with_index.reject { |(_, v), _| @unknown.key?(v) || @rename.key?(v) }
          next if kept.empty?

          join = @f.block_named(name)
          kept.each { |(n, v), _| join.params << [v, @types&.fetch(n) || "i64"] }
          @passed.fetch(name).each do |from, values|
            args = kept.map { |(_, v), k| values[k] || raise("#{@f.name}: #{v} has no value from #{from}") }
            edges(@f.block_named(from), join, sides) { |target| target[1] += args }
          end
        end
        return @f.changed!(:insts) if sides.empty?

        @f.place_before(sides)
        @f.changed!(:cfg)
      end

      private

      # Yields each target of `from` that is `join`, on a jump that can pass
      # values.
      #: (Block from, Block join, Hash[String, Array[Block]] sides) { ([String, Array[String]]) -> void } -> void
      def edges(from, join, sides)
        last = from.insts.last
        last.targets.each_with_index do |target, k|
          next unless target[0] == join.name

          if last.op != :jump
            side = @f.unplaced_block
            side.cold = from.cold || join.cold
            (sides[join.name] ||= []) << side
            last.targets[k] = [side.name, []]
            target = [join.name, []] #: [String, Array[String]]
            side.insts << Inst.new(:jump, targets: [target])
          end
          yield target
        end
      end

      #: () { (String, Array[String?]) -> void } -> void
      def each_param
        @params.each do |name, params|
          from = @passed.fetch(name)
          params.each_value.with_index { |v, k| yield v, from.map { |_, values| values[k] } }
        end
      end

      #: (String v) -> String
      def resolve(v)
        v = @rename[v] while @rename.key?(v)
        v
      end

      # `{ block => mask }`: the variables that need a parameter there. A
      # setting in a block between a predecessor and the immediate dominator
      # of the join means that different values can meet.
      #: (Hash[String, Integer] live) -> Hash[String, Integer]
      def find_joins(live)
        set = @set.dup
        found = {} #: Hash[String, Integer]
        places = [] #: Array[[String, Array[String]]]
        @order.each do |b|
          from = @preds.fetch(b.name)
          places << [b.name, from] if from.size > 1 && !live[b.name].zero?
        end
        loop do
          moved = false
          places.each do |name, from|
            want = live[name] & ~found.fetch(name, 0)
            next if want.zero?

            stop = @idom[name]
            mask = 0
            # The ways from more than two blocks can have a part in common.
            # A block that thousands of calls can jump to has long ones.
            seen = from.size > 2 ? {} : nil #: Hash[String, true]?
            from.each do |p|
              while p != stop
                if seen
                  break if seen.key?(p)

                  seen[p] = true
                end
                mask |= set.fetch(p, 0)
                break if (want & ~mask).zero?

                p = @idom.fetch(p) #: String
              end
            end
            mask &= want
            next if mask.zero?

            found[name] = found.fetch(name, 0) | mask
            set[name] = set.fetch(name, 0) | mask
            moved = true
          end
          break unless moved && @cyclic
        end
        found
      end
    end
  end
end
