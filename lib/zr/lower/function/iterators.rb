# frozen_string_literal: true

module Zr
  class Lower
    class Function
      # `recv.each { |x| ... }` and `n.times { |i| ... }` run inline. The
      # loop is at the site, and the block's body is in the site's own
      # function. The block's locals are record slots of the site, and it
      # reads the scope's locals as the site does. The cost of a block
      # call (the descriptor, the builtin's frame, the yield, the block's
      # prologue and record) occurs once per loop, not once per iteration.
      #
      # The program sees the same behavior as the call. During the loop,
      # two frames are under the caller's (`zr_iter_enter`): the builtin's
      # and the block's, which gets the body's lines, so a backtrace is
      # the same. An unwind from the body goes to the site's own region,
      # which puts the caller's frame back on top, then continues the
      # unwind. The loop's end and a `break` also restore it. A `return`
      # leaves through the caller's epilogue, which unlinks everything.
      # `break` returns from the site, and `next` and `redo` act on the
      # loop, as in a `while`. The site tests the receiver once (an Array
      # or a fixnum, with the method's gate clear). All other receivers
      # use the normal call with the block descriptor.
      #
      # Only a block that passes `Scope.iterator_template?` runs this way:
      # at most one parameter, no inner block (its locals would need an
      # Env), no binding, no super, no def.
      module Iterators
        # @type instance: Function
        # @rbs @doubles: Hash[Integer, Integer]
        # @rbs @f: IR::Function
        # @rbs @inline_scope: Iterators::InlineScope?
        # @rbs @l: Lower
        # @rbs @line: Integer?
        # @rbs @line_rec: String?
        # @rbs @loops: Array[Loop]
        # @rbs @qnil: String
        # @rbs @raw_block: Symbol?
        # @rbs @rec: String
        # @rbs @regions: Array[Regions::Region]
        # @rbs @sp: Integer
        # @rbs @task: Machine::Layout
        # @rbs @task_addr: String

        # The block's locals as record slots of the site's function. It
        # is used in place of the block's scope while its body lowers.
        class InlineScope
          # @rbs @slots: Hash[Symbol, Integer]

          attr_reader :raw_block #: nil

          #: (Hash[Symbol, Integer] slots) -> void
          def initialize(slots)
            @slots = slots
            # An inline scope is never a raw block's own scope, so this
            # never becomes anything else; kept nil rather than left
            # unset, for the same ivar shape as `Function#raw_block`.
            @raw_block = nil
          end

          #: (Hir::Local | Hir::Assign node) -> Integer
          def slot_index(node)
            @slots.fetch(node.name)
          end
        end

        private

        # Whether the site runs `node` inline.
        #: (Hir::Send node) -> bool
        def iterator_template?(node)
          !traced? && !@l.internal? && Scope.iterator_template?(node)
        end

        # The send with its block: inline if the receiver permits it, else
        # as a call.
        #: (Hir::Send node, String recv, String argv, String argc) -> String
        def iterate(node, recv, argv, argc)
          fast = @f.label
          slow = @f.aside(@f.label)
          merge, (result,) = @f.block(["i64"]) #: [String, [String]]
          case node.name
          when :each
            cell = @f.label
            array = @f.label
            other = @f.label
            ranged = @f.label
            @f.brif(@f.band(@f.icmp("eq", @f.band(recv, imm(7)), imm(0)), @f.icmp("ugt", recv, @qnil)), cell, slow)
            switch(cell)
            klass = class_word(recv)
            @f.brif(@f.band(@f.icmp("eq", klass, global("G_ARRAY")), each_gate_clear("GATE_EACH")), array, other)
            switch(array)
            # An empty Array runs no body, so it needs no frames.
            empty = @f.label
            filled = @f.label
            @f.brif(@f.icmp("eq", array_len(recv), imm(0)), empty, filled)
            switch(empty)
            @f.jump(merge, [recv])
            switch(filled)
            @f.jump(merge, [loop_in_place(node, recv, :array)])
            switch(other)
            @f.brif(@f.band(@f.icmp("eq", klass, global("G_RANGE")), each_gate_clear("GATE_RANGE_EACH")), ranged, slow)
            switch(ranged)
            # A Range of fixnums loops over its ends. Other ranges use the call.
            bounds = @f.stack_addr(@f.slot(16))
            @f.brif(kernel("zr_range_fix_bounds", recv, bounds), fast, slow)
            switch(fast)
            @f.jump(merge, [loop_in_place(node, recv, :range, bounds)])
          when :map, :select
            cell = @f.label
            @f.brif(@f.band(@f.icmp("eq", @f.band(recv, imm(7)), imm(0)), @f.icmp("ugt", recv, @qnil)), cell, slow)
            switch(cell)
            klass = class_word(recv)
            gate = node.name == :map ? "GATE_MAP" : "GATE_SELECT"
            @f.brif(@f.band(@f.icmp("eq", klass, global("G_ARRAY")), gates_clear(gate)), fast, slow)
            switch(fast)
            @f.jump(merge, [loop_in_place(node, recv, :array)])
          when :upto
            # From one fixnum to another, the loop is the one of a Range of
            # fixnums, over these two ends. <internal:numeric> counts with
            # `>` and `succ`, so a program that redefines either sends them.
            limit = @f.fetch("i64", argv)
            fix = @f.icmp("ne", @f.band(@f.band(recv, limit), imm(1)), imm(0))
            @f.brif(@f.band(fix, gates_clear("GATE_UPTO", "GATE_GT", "GATE_SUCC")), fast, slow)
            switch(fast)
            bounds = @f.stack_addr(@f.slot(16))
            @f.store(recv, bounds, 0)
            @f.store(limit, bounds, 8)
            @f.jump(merge, [loop_in_place(node, recv, :range, bounds)])
          when :times
            fix = @f.icmp("ne", @f.band(recv, imm(1)), imm(0))
            # <internal:numeric> counts with `<` and `succ`, so a program that
            # redefines either sends them from times as well.
            @f.brif(@f.band(fix, gates_clear("GATE_TIMES", "GATE_LT", "GATE_SUCC")), fast, slow)
            switch(fast)
            @f.jump(merge, [loop_in_place(node, recv, :times)])
          end
          switch(slow)
          @f.jump(merge, [call_with_block(node, recv, argv, argc)])
          switch(merge)
          result
        end

        # The loop. Link the two frames and reserve the block's locals
        # (then the index, a fixnum). Each iteration puts the next value
        # into the parameter's slot, sets the block's other locals to nil
        # as a call does, and runs the body. It reads an Array's length
        # again in each iteration, as `zr_ary_each` does. A Range's ends
        # are in `bounds`. Returns the receiver.
        #: (Hir::Send node, String recv, Symbol kind, ?String? bounds) -> String
        def loop_in_place(node, recv, kind, bounds = nil)
          # `bounds` is set for a :range loop, and `made_at` and `got` for
          # a `map` or `select`; each is read only then:
          # @type var made_at: Integer
          # @type var got: String
          ends = bounds #: String
          block = node.block #: Hir::Block
          frame = @l.layout("Frame")
          fn = @l.block(block, self)
          at_node(node)
          recs = @f.stack_addr(@f.slot(2 * frame.size))
          block_rec = @f.iadd(recs, imm(frame.size))
          kernel("zr_iter_enter", recs, recv, sym_word(node.name), @f.symbol_value(@f.symbol("zr_meta_#{fn}")))
          base = reserve(Scope.loop_slots(node))
          index_at = value_offset(base + block.locals.size)
          slots = block.locals.each_with_index.to_h { |name, i| [name, base + i] }
          doubles = keep_doubles(block, slots)
          param = block.params.required.first
          @f.store(kind == :range ? @f.fetch("i64", ends, 0) : imm(1), @rec, index_at, mark: IR::Inst::PLAIN)
          if %i[map select].include?(node.name)
            made_at = value_offset(base + block.locals.size + 1)
            step, (got,) = @f.block(["i64"]) #: [String, [String]]
          end
          head = @f.label
          body = @f.label
          take = @f.label
          out = @f.label
          done, (value,) = @f.block(["i64"]) #: [String, [String]]
          loop = Loop.new(head: head, body: body, done: done, depth: @regions.size, slots: @sp, step: step)
          @loops << loop
          unlink = Regions::Region.new(@f.cold(@f.label), nil, nil, [@inline_scope, @line_rec])
          @regions << unlink
          # `map` and `select` make an Array as their builtins do (the
          # receiver's length, or 4), and push to it in the step.
          @f.store(checked(kernel("zr_ary_made", node.name == :map ? array_len(recv) : imm(4))), @rec, made_at) if step
          @f.jump(head)
          switch(head)
          i = @f.fetch("i64", @rec, index_at)
          case kind
          when :array then @f.brif(@f.icmp("slt", i, @f.bor(@f.ishl(array_len(recv), imm(1)), imm(1))), take, out)
          when :times then @f.brif(@f.icmp("slt", i, recv), take, out)
          when :range then @f.brif(@f.icmp("sle", i, @f.fetch("i64", ends, 8)), take, out)
          end
          switch(take)
          @f.store(@f.iadd(i, imm(2)), @rec, index_at, mark: IR::Inst::PLAIN)
          if param
            v = kind == :array ? @f.fetch("i64", element_address(array_ptr(recv), @f.sshr(i, imm(1))), region: :malloc) : i
            @f.store(v, @rec, value_offset(slots.fetch(param)), mark: kind == :array ? IR::Inst::ACCESS : IR::Inst::PLAIN)
          end
          slots.each { |name, slot| clear(slot, slot + 1) unless name == param }
          clear_doubles(doubles)
          @f.jump(body)
          switch(body)
          saved_scope = @inline_scope
          saved_rec = @line_rec
          @inline_scope = InlineScope.new(slots)
          @line_rec = block_rec
          @line = nil
          if step
            last = block.body ? expr(block.body) : @qnil
            @f.jump(step, [last]) unless @f.terminated?
          else
            unused(block.body, popped: false) if block.body
            unless @f.terminated?
              preempt
              @f.jump(head)
            end
          end
          @inline_scope = saved_scope
          @line_rec = saved_rec
          @line = nil
          doubles.each { |slot| @doubles.delete(slot) }
          collect(node, recv, loop, got, base) if step
          @regions.pop
          @loops.pop
          switch(out)
          @f.jump(done, [step ? @f.fetch("i64", @rec, made_at) : recv])
          # An unwind from the body: put the caller's frame back on top,
          # then go to the outer landing block.
          switch(unlink.landing, open: true)
          relink
          @f.jump(landing)
          switch(done)
          relink
          release(base)
          value
        end

        # The function's record is the top of the task's chain again, after
        # the two frames of an inline loop.
        #: () -> void
        def relink
          @f.store(@rec, @task_addr, off(@task, "top"), region: :task, mark: IR::Inst::LINK)
        end

        # The step of an inline `map` or `select`: push the body's value
        # (`map`), or else, if the value is truthy, the element now at the
        # index (`select`; nil if the block shortened the Array, as
        # CRuby's rb_ary_elt gives), then go to the loop's head. The index
        # and the new Array are the slots above the block's locals at
        # `base` (`Scope.loop_slots`).
        #: (Hir::Send node, String recv, Loop loop, String got, Integer base) -> void
        def collect(node, recv, loop, got, base)
          # The loop of a `map` or `select` has a step, and its send a block.
          step = loop.step #: String
          block = node.block #: Hir::Block
          switch(step)
          index_at = value_offset(base + block.locals.size)
          made = @f.fetch("i64", @rec, value_offset(base + block.locals.size + 1))
          if node.name == :map
            # It has room for the elements that the receiver had.
            kernel("zr_ary_push", made, got)
          else
            keep = @f.label
            onward = @f.label
            @f.brif(truthy(got), keep, onward)
            switch(keep)
            # The index slot already holds the next index, as a fixnum.
            at = @f.isub(@f.sshr(@f.fetch("i64", @rec, index_at), imm(1)), imm(1))
            checked(kernel("zr_ary_pushed", made, kernel("zr_ary_at", recv, at)))
            @f.jump(onward)
            switch(onward)
          end
          preempt
          @f.jump(loop.head)
        end
      end
    end
  end
end
