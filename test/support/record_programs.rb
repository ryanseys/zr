# frozen_string_literal: true

require_relative "../../lib/zr/ir/passes"
require_relative "../../lib/zr/obj/model"
require_relative "ir_interp"

module Zr
  module Test
    # Random functions with a record (`IR::Function#record`), and the code
    # that looks at it, for the passes that move values between the record
    # and registers. Each one has the shape of what the lowering makes: it
    # links its record, keeps locals and the staged operands of its calls in
    # slots, marks the slots that are free again, jumps out of nested code
    # to a loop or a landing block, and unlinks the record at each return.
    #
    # Four functions stand for the other code:
    # - `observe` sees frames. For each record of the chain it adds the
    #   header, the set of the cells in the live slots, and the values of
    #   the named slots to the static `seen`. It also writes `serial`.
    # - `take` gets the address of a row of slots, as a callee gets its
    #   `argv`. It adds each value to `seen`, and puts new cells in the
    #   slots. It can get the record too, as a call of `super` does, and
    #   reads its line.
    # - `keep` does the same, and then calls `observe`: a callee can put an
    #   object in its `argv`, and its caller's record keeps it alive.
    # - `enter` links a record of the caller's on top, as the kernel does
    #   for an inline loop.
    #
    # Each local can have a double after the slots (`Record#doubles`). The
    # slot of the local is then HELD, and `observe` reads the double of a
    # named slot that is.
    #
    # A pass is correct when a program returns the same value and leaves the
    # same `seen`. A number from CELL on stands for a cell, so a slot that
    # `observe` misses, or a stale one that it reads, changes the set.
    class RecordPrograms
      E = IR::Effects
      ACCESS, CLEAR, PLAIN, LINK, UNLINK = %w[ACCESS CLEAR PLAIN LINK UNLINK].map { |name| IR::Inst.const_get(name) }
      # The record: prev, line, serial, live, self, then the slots.
      LINE = 8
      SERIAL = 16
      LIVE = 24
      OWNER = 32
      HEADER = 40
      LOCALS = 4
      # The staging slots, and the ones of a record that is too long for a
      # mask.
      STAGED = 9
      LONG = 70
      CELL = 1 << 40
      # What `observe` adds to its answer when the caller has to unwind.
      UNWIND = 1 << 50
      # The word of a slot whose value is in the double of its local.
      HELD = 36

      # The interpreter, with a stack that starts with garbage in each frame.
      class World < IR::Interp
        def enter(...)
          sp = @sp
          super.tap { ((@sp + 16)...sp).step(8) { |at| @memory.write(at, 8, CELL + 61) } }
        end
      end

      def initialize(seed)
        @rng = Random.new(seed)
        # Slots that code with an Env uses, or slots whose value a reader
        # wants, but not both.
        @shared = @rng.rand(3).zero? ? 1 : 0
        @named = @shared.zero? && @rng.rand(2).zero? ? LOCALS : 0
        @count = @rng.rand(10).zero? ? LONG : LOCALS + STAGED
        @doubled = @rng.rand(3).positive?
      end

      # `[value, seen]` of `main(a, b)` in `functions`.
      def self.answer(functions, args)
        interp = World.new(functions, data: data)
        value = interp.answer("main", args)
        at = interp.instance_variable_get(:@data_at)
        raise "main left its record linked" unless interp.memory.read(at.fetch("top"), 8).zero?

        [value, interp.memory.read(at.fetch("seen"), 8)]
      end

      def self.data = %w[top seen].map { |name| Obj::Datum.new(name, :bss, 8) }

      def functions = [main, observe, take("take"), take("keep"), enter]

      private

      # --- the other code -------------------------------------------------

      def observe
        f = IR::Function.new("observe", [], "i64")
        seen, top = %w[seen top].map { |name| f.symbol_addr(f.symbol(name)) }
        zero, one = f.iconst("i64", 0), f.iconst("i64", 1)
        head, (rec, sum) = f.block(%w[i64 i64])
        frame, out, slots, slot, last, cells, values, next_value, named = Array.new(9) { f.label }
        f.jump(head, [f.fetch("i64", top), f.fetch("i64", seen)])
        f.switch(head)
        f.brif(f.icmp("ne", rec, zero), frame, out)

        f.switch(frame)
        serial = f.fetch("i64", rec, SERIAL)
        header = mix(f, mix(f, sum, f.fetch("i64", rec, LINE)), serial)
        f.store(f.iadd(serial, one), rec, SERIAL)
        live = f.fetch("i64", rec, LIVE)
        counted = f.icmp("eq", f.band(live, one), zero)
        # `named` is a field of the record's meta in the runtime. Here only
        # the record of `main` has slots.
        slots_of = f.csel(f.icmp("eq", live, zero), zero, f.iconst("i64", @count))
        named_of = f.csel(f.icmp("eq", live, zero), zero, f.iconst("i64", @named))
        f.jump(slots)

        # The set of the cells in the live slots, and in the header.
        f.switch(slots)
        loop_head, (i, set) = f.block(%w[i64 i64])
        f.jump(loop_head, [zero, cell_bit(f, f.fetch("i64", rec, OWNER))])
        f.switch(loop_head)
        f.brif(f.icmp("slt", i, slots_of), slot, last)
        f.switch(slot)
        here = f.csel(live_slot(f, live, counted, i), f.fetch("i64", f.iadd(rec, f.ishl(i, f.iconst("i64", 3))), HEADER), zero)
        f.jump(cells)
        f.switch(cells)
        f.jump(loop_head, [f.iadd(i, one), f.bor(set, cell_bit(f, here))])

        # The values of the named slots. One that is not live is empty.
        f.switch(last)
        value_head, (k, acc) = f.block(%w[i64 i64])
        f.jump(value_head, [zero, mix(f, header, set)])
        f.switch(value_head)
        f.brif(f.icmp("slt", k, named_of), values, named)
        f.switch(values)
        v = f.csel(live_slot(f, live, counted, k), f.fetch("i64", f.iadd(rec, f.ishl(k, f.iconst("i64", 3))), HEADER), zero)
        if @doubled
          double = f.fetch("i64", f.iadd(rec, f.ishl(k, f.iconst("i64", 3))), slot(@count))
          v = f.csel(f.icmp("eq", v, f.iconst("i64", HELD)), double, v)
        end
        f.jump(next_value)
        f.switch(next_value)
        f.jump(value_head, [f.iadd(k, one), mix(f, acc, v)])
        f.switch(named)
        f.jump(head, [f.fetch("i64", rec), acc])

        f.switch(out)
        f.store(sum, seen)
        cell = cell(f, sum)
        f.ret(f.csel(f.icmp("eq", f.band(f.sshr(sum, f.iconst("i64", 7)), f.iconst("i64", 7)), one), f.iadd(cell, f.iconst("i64", UNWIND)), cell))
        f
      end

      # Whether the slot `i` holds a Value (`zr_live_slot`).
      def live_slot(f, live, counted, i)
        one = f.iconst("i64", 1)
        in_count = f.uextend("i64", f.icmp("slt", i, f.sshr(live, one)))
        in_mask = f.band(f.sshr(live, f.band(f.iadd(i, one), f.iconst("i64", 63))), one)
        f.icmp("ne", f.csel(counted, in_count, in_mask), f.iconst("i64", 0))
      end

      # The bit of the cell `v` in a set, or 0 for a number.
      def cell_bit(f, v)
        bit = f.ishl(f.iconst("i64", 1), f.band(v, f.iconst("i64", 63)))
        f.csel(f.icmp("uge", v, f.iconst("i64", CELL)), bit, f.iconst("i64", 0))
      end

      def cell(f, v) = f.bor(f.band(v, f.iconst("i64", 31)), f.iconst("i64", CELL))

      def take(name)
        f = IR::Function.new(name, %w[i64 i64 i64], "i64")
        at, n, home = f.args
        seen = f.symbol_addr(f.symbol("seen"))
        head, (i, sum) = f.block(%w[i64 i64])
        body, out, given, alone = Array.new(4) { f.label }
        before = f.fetch("i64", seen)
        f.brif(home, given, alone)
        f.switch(given)
        f.jump(head, [f.iconst("i64", 0), mix(f, before, f.fetch("i64", home, LINE))])
        f.switch(alone)
        f.jump(head, [f.iconst("i64", 0), before])
        f.switch(head)
        f.brif(f.icmp("slt", i, n), body, out)
        f.switch(body)
        slot = f.iadd(at, f.ishl(i, f.iconst("i64", 3)))
        acc = mix(f, sum, f.fetch("i64", slot))
        f.store(cell(f, acc), slot)
        f.jump(head, [f.iadd(i, f.iconst("i64", 1)), acc])
        f.switch(out)
        f.store(sum, seen)
        f.call(f.callee("observe", [], "i64", effects: E::ALL)) if name == "keep"
        f.ret(cell(f, sum))
        f
      end

      def enter
        f = IR::Function.new("enter", ["i64"], "i64")
        rec = f.args[0]
        top = f.symbol_addr(f.symbol("top"))
        home = f.fetch("i64", top)
        zero = f.iconst("i64", 0)
        { 0 => home, LINE => f.iconst("i64", 7), SERIAL => zero, LIVE => zero, OWNER => f.fetch("i64", home, OWNER) }.each do |at, v|
          f.store(v, rec, at)
        end
        f.store(rec, top)
        f.ret(zero)
        f
      end

      def mix(f, sum, v) = f.iadd(f.imul(sum, f.iconst("i64", 31)), v)

      # --- main -----------------------------------------------------------

      def main
        @f = f = IR::Function.new("main", %w[i64 i64], "i64")
        doubles = slot(@count)...slot(@count + (@doubled ? LOCALS : 0))
        slot = f.slot(doubles.end)
        @inner = f.slot(HEADER)
        @rec = f.stack_addr(slot)
        f.record = IR::Record.new(slot: slot, values: HEADER, live: LIVE, sees: E::FRAMES, shared: @shared.zero? ? [] : [HEADER...slot(@shared)],
                                  written: [SERIAL], held: [OWNER], named: @named.zero? ? [] : [HEADER...slot(@named), doubles],
                                  relinks: ["enter"], doubles: doubles)
        @top = f.symbol_addr(f.symbol("top"))
        @cells = f.args.map { |v| cell(f, v) }
        @prev = f.fetch("i64", @top)
        @zero = f.iconst("i64", 0)
        sees if @rng.rand(4).zero?
        f.store(@prev, @rec)
        f.store(f.iconst("i64", 1), @rec, LINE)
        f.store(@zero, @rec, SERIAL)
        f.store(f.iconst("i64", @count << 1), @rec, LIVE)
        f.store(@cells[0], @rec, OWNER)
        @shared.times { |i| f.store(@cells[1], @rec, slot(i)) }
        clear(@shared)
        doubles.step(8) { |at| f.store(f.bitcast("f64", @zero), @rec, at, mark: CLEAR) }
        link
        @sp = LOCALS
        @loops = []
        @rounds = 0
        @landings = [f.cold(f.label)]
        @unwinds = false
        @rng.rand(3).times { |i| assign(i, value) }
        statements(3)
        leave(value) unless f.terminated?
        if @unwinds
          f.switch(@landings[0])
          clear(LOCALS)
          leave(value)
        end
        f
      end

      def link = @f.store(@rec, @top, region: :task, mark: LINK)

      def clear(from, to = @count)
        (from...to).each { |i| @f.store(@zero, @rec, slot(i), mark: CLEAR) }
      end

      def leave(v)
        @f.store(@prev, @top, region: :task, mark: UNLINK)
        @f.ret(v)
      end

      def assign(i, v, mark = ACCESS) = @f.store(v, @rec, slot(i), mark: mark)

      def statements(depth)
        @rng.rand(1..4).times do
          statement(depth)
          return if @f.terminated?
        end
      end

      def statement(depth)
        case @rng.rand(depth.zero? ? 9 : 16)
        when 0, 1 then assign(local, value)
        when 2 then @f.store(number, @rec, LINE)
        when 3 then assign(local, sees)
        when 4, 5 then assign(local, staged(depth))
        when 6 then assign(local, @f.fetch("i64", @rec, SERIAL))
        when 7 then @doubled ? hold(local, value) : assign(local, number, PLAIN)
        when 8 then @rng.rand(3).zero? ? jump_out : clear((i = @rng.rand(@shared...LOCALS)), i + 1)
        when 9, 10, 11 then branch(depth - 1)
        when 12, 13 then loop_of(depth - 1)
        when 14 then guarded(depth - 1)
        else inner(depth - 1)
        end
      end

      # `v` goes to the double of the local `i`.
      def hold(i, v)
        assign(i, @f.iconst("i64", HELD))
        @f.store(@f.bitcast("f64", v), @rec, slot(@count + i), mark: PLAIN)
      end

      # What the local `i` has, in its slot or in its double.
      def read(i)
        v = @f.fetch("i64", @rec, slot(i))
        return v unless @doubled

        @f.csel(@f.icmp("eq", v, @f.iconst("i64", HELD)), @f.bitcast("i64", @f.fetch("f64", @rec, slot(@count + i))), v)
      end

      # A call that sees frames. Its caller unwinds for some answers.
      def sees
        r = @f.call_val(@f.callee("observe", [], "i64", effects: E::ALL))
        return r unless @landings && @rng.rand(3).zero?

        go = @f.label
        @unwinds ||= @landings.size == 1
        @f.brif(@f.icmp("uge", r, @f.iconst("i64", UNWIND)), @landings.last, go)
        @f.switch(go)
        r
      end

      # A call whose operands are in slots, on one or two paths: a call that
      # gets their address, and one that gets them another way, so that the
      # slots are free before it.
      def staged(depth)
        n = @rng.rand(1..3)
        return value if @sp + n > LOCALS + STAGED

        base = @sp
        @sp += n
        n.times { |i| assign(base + i, depth.positive? && @rng.rand(3).zero? ? staged(depth - 1) : value) }
        r = case @rng.rand(4)
            when 0 then takes(base, n)
            when 1 then sees
            when 2 then direct(base, n)
            else
              yes, no = @f.label, @f.cold(@f.label)
              merge, (result,) = @f.block(["i64"])
              @f.brif(condition, yes, no)
              @f.switch(yes)
              @f.jump(merge, [direct(base, n)])
              @f.switch(no)
              @f.jump(merge, [takes(base, n)])
              @f.switch(merge)
              result
            end
        r = @f.fetch("i64", @rec, slot(base)) if @rng.rand(4).zero?
        clear(base, @sp)
        @sp = base
        r
      end

      def takes(base, n)
        name, effects = @rng.rand(2).zero? ? ["take", E::REGIONS] : ["keep", E::ALL]
        home = @rng.rand(3).zero? ? @rec : @f.iconst("i64", 0)
        @f.call_val(@f.callee(name, %w[i64 i64 i64], "i64", effects: effects),
                    [@f.iadd(@rec, @f.iconst("i64", slot(base))), @f.iconst("i64", n), home])
      end

      def direct(base, n)
        clear(base, base + n)
        sees
      end

      def condition = @f.icmp(%w[eq ne slt ult].sample(random: @rng), value, value)

      def branch(depth)
        yes, no, done = @f.label, @f.label, @f.label
        @f.cold(yes) if @rng.rand(3).zero?
        @f.brif(condition, yes, no)
        ended = [yes, no].map do |arm|
          @f.switch(arm)
          statements(depth) unless @rng.rand(4).zero?
          leave(value) if !@f.terminated? && @rng.rand(6).zero?
          @f.jump(done) unless (left = @f.terminated?)
          left
        end
        @f.switch(done, open: true)
        leave(value) if ended.all?
      end

      # A loop of at most three rounds, whose counter is a slot too.
      def loop_of(depth)
        return if @rounds > 2 || @sp + 1 > LOCALS + STAGED

        at = @sp
        @sp += 1
        @rounds += 1
        mark = @rng.rand(2).zero? ? PLAIN : ACCESS
        assign(at, @zero, mark)
        head, body, out = @f.label, @f.label, @f.label
        @loops << [head, out, @sp]
        @f.jump(head)
        @f.switch(head)
        i = @f.fetch("i64", @rec, slot(at))
        @f.brif(@f.icmp("slt", i, @f.iconst("i64", @rng.rand(1..3))), body, out)
        @f.switch(body)
        assign(at, @f.iadd(i, @f.iconst("i64", 1)), mark)
        statements(depth)
        @f.jump(head) unless @f.terminated?
        @loops.pop
        @f.switch(out)
        clear(at, @sp)
        @sp = at
      end

      # `break` or `next`, out of the staging of the calls around it.
      def jump_out
        head, out, level = @loops.last
        return unless head

        clear(level)
        @f.jump(@rng.rand(2).zero? ? head : out)
      end

      # Code whose calls unwind to a landing block here.
      def guarded(depth)
        landing, done = @f.cold(@f.label), @f.label
        @landings << landing
        # A jump into the landing block that no call makes, so it exists.
        go = @f.label
        @f.brif(condition, landing, go)
        @f.switch(go)
        statements(depth)
        @f.jump(done) unless @f.terminated?
        @landings.pop
        @f.switch(landing)
        clear(@sp)
        statements(0)
        @f.jump(done) unless @f.terminated?
        @f.switch(done)
      end

      # Code that runs with a second record on top, in one round of a loop.
      def inner(depth)
        return if @inside

        @inside = true
        @f.call(@f.callee("enter", ["i64"], "i64", effects: E::ALL), [@f.stack_addr(@inner)])
        landing, done = @f.cold(@f.label), @f.label
        outer = @landings
        loops = @loops
        @loops = []
        @landings = [*outer, landing]
        statements(depth)
        @f.jump(done) unless @f.terminated?
        @landings = outer
        @loops = loops
        @f.switch(landing, open: true)
        link
        clear(@sp)
        @f.jump(done)
        @f.switch(done)
        link
        @inside = false
      end

      def slot(i) = HEADER + (8 * i)

      def local = @rng.rand(@shared...LOCALS)

      def number = @f.iconst("i64", @rng.rand(4))

      def value
        case @rng.rand(7)
        when 0 then @cells[@rng.rand(2)]
        when 1 then number
        when 2, 3, 4, 5 then read(@rng.rand(LOCALS))
        else @f.iadd(value, value)
        end
      end
    end
  end
end
