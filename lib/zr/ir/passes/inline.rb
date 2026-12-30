# frozen_string_literal: true
# typed: false

module Zr
  module IR
    module Passes
      # Inlines the small functions of a unit at their call sites: a type or
      # class test, a read with a bounds test, that the kernel leaves as a
      # call in a loop. Such a function has at most LIMIT instructions, at
      # most SLOT_BYTES of stack, and calls only where its work is done or
      # where it is on a slow path (`small?`). The pass copies the callee
      # into the caller: the parameters become the arguments, the slots
      # become caller slots, and each `return` becomes a jump to the block
      # after the call, which takes the result as its parameter. The pass
      # inlines the calls in a callee first, so a callee can become small
      # (zr_class_of after zr_fixnum_p). A cycle stays as calls. The original
      # function stays in the unit, because the unit exports it.
      #
      # A function with a root frame stays a call, and so does one that reads
      # the frames of its callers, or the chain of the kernel's root frames
      # (`Function#peeks`). `RecordWords` knows such an access only by the
      # effects of a call: in a copy, it would be a plain load of an address
      # that nothing connects with the caller's record.
      class Inline
        # @rbs @by_name: Hash[String, Function]
        # @rbs @outputs: Array[Function]
        # @rbs @sources: Hash[String, Function]
        # @rbs @state: Hash[String, Symbol]
        # @rbs @calls: Hash[String, Hash[String, bool]]

        LIMIT = 24
        # The most instructions on the slow paths of a callee.
        SLOW_LIMIT = 16
        # Each call site gets a copy of the callee slots, so a callee with a
        # large buffer stays a call.
        SLOT_BYTES = 128

        #: (Array[Function] functions) -> Array[Function]
        def self.run(functions) = new(functions).run

        # `sources` are functions that can be inlined but that this pass
        # does not change, because a pass inlined them already: the kernel
        # under a core file (`Cache::Lowering::Core`).
        #: (Array[Function] functions, ?sources: Array[Function]) -> void
        def initialize(functions, sources: [])
          @by_name = functions.to_h { |f| [f.name, f] }
          @outputs = @by_name.values
          @sources = {}
          sources.each { |f| @by_name[f.name] ||= @sources[f.name] = f }
          @state = {}
          @calls = Hash.new { |h, name| h[name] = {} }
        end

        #: () -> Array[Function]
        def run
          @outputs.each { |f| inlinable?(f.name) }
          @outputs
        end

        # Whether the function `name` is one that this pass inlines, once it
        # ran.
        #: (String name) -> bool
        def inlined?(name) = @state[name] == :small

        # The colocated symbols that the calls of the function `name` named,
        # before this pass inlined any of them: a `Cache::Lowering::Core` entry depends on
        # what each of them is.
        #: (String name) -> Array[String]
        def calls(name) = @calls[name].keys

        private

        # Whether the function is small enough to inline, after its own calls
        # are inlined. The first question inlines them (not those of a
        # source, which are inlined already).
        #: (String name) -> bool
        def inlinable?(name)
          case @state[name]
          when :small then return true
          when :no, :busy then return false
          end
          @state[name] = :busy
          f = @by_name.fetch(name)
          inline_into(f) unless @sources.key?(name)
          @state[name] = small?(f) ? :small : :no
          @state[name] == :small
        end

        # Not too many instructions, and little stack in the slots that are
        # still read (a slot that Mem2Reg promoted does not count). A call
        # is on a slow path, or it is the last thing that the function does:
        # then a copy costs its few instructions, and saves a call.
        #: (Function f) -> bool
        def small?(f)
          return false if f.record || f.peeks

          count = slow = 0
          read = [] #: Array[String]
          f.blocks.each do |b|
            b.insts.each_with_index do |i, k|
              case i.op
              when :call_indirect, :va_list then return false
              when :call then return false unless b.cold || last_call?(f, b, k)
              when :stack_addr then read << i.args[0]
              end
              b.cold ? slow += 1 : count += 1
            end
          end
          count <= LIMIT && slow <= SLOW_LIMIT && read.uniq.sum { |slot| slot_of(f, slot).bytes } <= SLOT_BYTES
        end

        # Whether only a `return` comes after the instruction at `k` of `b`,
        # in the block or in the one that it jumps to.
        #: (Function f, Block b, Integer k) -> bool
        def last_call?(f, b, k)
          follows = b.insts[k + 1]
          return false if follows.nil?
          return true if follows.op == :return
          return false unless follows.op == :jump

          f.block_named(follows.targets[0][0]).insts.first.op == :return
        end

        #: (Function f, String name) -> Slot
        def slot_of(f, name) = f.slots.fetch(name.delete_prefix("ss").to_i)

        # Expands each site in turn. The blocks before a site's block have no
        # site, and the copy of the callee comes after it, so the search for
        # the next site starts at that block.
        #: (Function f) -> void
        def inline_into(f)
          expanded = false
          from = 0
          while (site = site_in(f, from))
            from, b, k, call, target = site
            expand(f, b, k, call, target)
            expanded = true
          end
          f.changed!(:cfg) if expanded
        end

        # A call in `f`, from the block at `from` on, to a function that this
        # pass inlines: the index of its block, the block, the index of the
        # call, the call and the callee.
        #: (Function f, Integer from) -> [Integer, Block, Integer, Inst, Function]?
        def site_in(f, from)
          callees = {} #: Hash[String, Callee]
          f.callees.each { |c| callees[c.fn] ||= c }
          (from...f.blocks.size).each do |n|
            b = f.blocks[n]
            b.insts.each_with_index do |i, k|
              next unless i.op == :call

              c = callees[i.callee]
              next if c.nil? || c.from || !c.colocated

              @calls[f.name][c.symbol] = true

              target = @by_name[c.symbol]
              next if target.nil? || target.equal?(f) || !inlinable?(target.name)

              return [n, b, k, i, target]
            end
          end
          nil
        end

        # Replaces the call at `k` of `b` with a copy of `target`. `b` ends
        # with a jump to the copy of the entry. If no block of `target` jumps
        # back to its entry, the entry parameters become the arguments (so a
        # constant argument folds in the copy). If not, the jump passes them.
        # The instructions after the call move to a block after the copy. That
        # block takes the result of the call as its parameter.
        #: (Function f, Block b, Integer k, Inst call, Function target) -> void
        def expand(f, b, k, call, target)
          # The copies go between `b` and `rest`, all placed at the end.
          rest = f.unplaced_block
          rest.insts.concat(b.insts.drop(k + 1))
          b.insts.slice!(k..)
          # A call has a result only when its callee returns a value.
          results = call.results.zip([target.ret_type]) #: Array[[String, String]]
          rest.params.concat(results)
          names = {} #: Hash[String, String]
          target.globals.each { |g| names[g.gv] = f.symbol(g.symbol, colocated: g.colocated) }
          target.blocks.each do |cb|
            cb.insts.each { |i| names[i.args[0]] ||= f.slot(slot_of(target, i.args[0]).bytes) if i.op == :stack_addr }
          end
          target.callees.each do |c|
            sig = target.sigs.find { |s| s.sig == c.sig } #: Sig
            names[c.fn] = f.callee(c.symbol, sig.params, sig.ret, colocated: c.colocated, from: c.from, effects: c.effects)
          end
          entry = target.entry_block
          passed = target.blocks.none? { |cb| cb.insts.last.targets&.any? { |(blk, _)| blk == entry.name } }
          entry.params.zip(call.args) { |(v, _), arg| names[v] = arg } if passed
          copies = target.blocks.map do |cb|
            nb = f.unplaced_block
            names[cb.name] = nb.name
            cb.params.each { |(v, _)| names[v] = f.value } unless passed && cb.equal?(entry)
            cb.insts.each { |i| i.results.each { |r| names[r] = f.value } }
            [cb, nb]
          end #: Array[[Block, Block]]
          copies.each do |cb, nb|
            nb.params.concat(cb.params.map { |(v, t)| [names.fetch(v), t] }) unless passed && cb.equal?(entry)
            cb.insts.each { |i| nb.insts << copy(i, names, rest) }
          end
          f.place_after(b, [*copies.map(&:last), rest])
          b.insts << Inst.new(:jump, targets: [[names.fetch(entry.name), passed ? [] : call.args]])
        end

        #: (Inst i, Hash[String, String] names, Block rest) -> Inst
        def copy(i, names, rest)
          return Inst.new(:jump, targets: [[rest.name, i.args.map { |a| renamed(a, names) }]]) if i.op == :return

          Inst.new(i.op, type: i.type, args: i.args.map { |a| renamed(a, names) }, results: i.results.map { |r| names.fetch(r) },
                   cond: i.cond, offset: i.offset, callee: i.callee && names.fetch(i.callee, i.callee), flags: i.flags,
                   targets: i.targets&.map { |(blk, args)| [names.fetch(blk), args.map { |a| renamed(a, names) }] },
                   region: i.region)
        end

        #: (untyped a, Hash[String, String] names) -> untyped
        def renamed(a, names) = a.is_a?(String) ? names.fetch(a, a) : a
      end
    end
  end
end
