# frozen_string_literal: true

require_relative "../../lib/zr/ir/passes"
require_relative "../../lib/zr/obj/model"
require_relative "ir_interp"

module Zr
  module Test
    # Random functions with a record (`IR::Function#record`), and the code
    # that looks at it, for the passes that move values between the record
    # and registers. A function links its record into the chain at `top`,
    # writes and reads its slots across branches, loops and calls, and
    # unlinks the record at each return.
    #
    # Two functions stand for the other code. `observe` sees frames: it
    # adds each word of the top record to the static `seen`, as the
    # collector or a backtrace reads them, and writes the `serial` word.
    # `take` gets the address of two slots, as a callee gets its `argv`,
    # and writes both. A pass is correct when a program returns the same
    # value and leaves the same `seen`.
    class RecordPrograms
      E = IR::Effects
      # The record: prev, line, serial, count, then the slots.
      HEADER = 32
      SLOTS = 6
      SHARED = 1

      def initialize(seed)
        @rng = Random.new(seed)
      end

      # `[value, seen]` of `main(a, b)` in `functions`.
      def self.answer(functions, args)
        data = %w[top seen].map { |name| Obj::Datum.new(name, :bss, 8) }
        interp = IR::Interp.new(functions, data: data)
        value = interp.answer("main", args)
        at = interp.instance_variable_get(:@data_at)
        raise "main left its record linked" unless interp.memory.read(at.fetch("top"), 8).zero?

        [value, interp.memory.read(at.fetch("seen"), 8)]
      end

      def functions = [main, observe, take]

      private

      # `seen = seen * 31 + word`, for each word of the top record.
      def observe
        f = IR::Function.new("observe", [], "i64")
        seen = f.symbol_addr(f.symbol("seen"))
        rec = f.fetch("i64", f.symbol_addr(f.symbol("top")))
        some, done = f.label, f.label
        f.brif(f.icmp("ne", rec, f.iconst("i64", 0)), some, done)
        f.switch(some)
        sum = f.fetch("i64", seen)
        count = f.fetch("i64", rec, 24)
        [8, 16, 24].each { |at| sum = mix(f, sum, f.fetch("i64", rec, at)) }
        head, (i, acc) = f.block(%w[i64 i64])
        body, out = f.label, f.label
        f.jump(head, [f.iconst("i64", 0), sum])
        f.switch(head)
        f.brif(f.icmp("slt", i, count), body, out)
        f.switch(body)
        v = f.fetch("i64", f.iadd(rec, f.ishl(i, f.iconst("i64", 3))), HEADER)
        f.jump(head, [f.iadd(i, f.iconst("i64", 1)), mix(f, acc, v)])
        f.switch(out)
        f.store(acc, seen)
        f.store(f.iadd(f.fetch("i64", rec, 16), f.iconst("i64", 1)), rec, 16)
        f.jump(done)
        f.switch(done)
        f.ret(f.fetch("i64", seen))
        f
      end

      def take
        f = IR::Function.new("take", ["i64"], "i64")
        at = f.args[0]
        seen = f.symbol_addr(f.symbol("seen"))
        a, b = f.fetch("i64", at), f.fetch("i64", at, 8)
        f.store(mix(f, mix(f, f.fetch("i64", seen), a), b), seen)
        f.store(f.iadd(b, f.iconst("i64", 3)), at)
        f.store(f.iadd(a, f.iconst("i64", 5)), at, 8)
        f.ret(f.iadd(a, b))
        f
      end

      def mix(f, sum, v) = f.iadd(f.imul(sum, f.iconst("i64", 31)), v)

      def main
        @f = f = IR::Function.new("main", %w[i64 i64], "i64")
        @count = SLOTS + 3
        slot = f.slot(HEADER + (8 * @count))
        @rec = f.stack_addr(slot)
        f.record = IR::Record.new(slot: slot, values: HEADER, sees: E::FRAMES, shared: [HEADER...(HEADER + (8 * SHARED))], written: [16])
        @top = f.symbol_addr(f.symbol("top"))
        @prev = f.fetch("i64", @top)
        zero = f.iconst("i64", 0)
        f.store(@prev, @rec)
        f.store(f.iconst("i64", 1), @rec, 8)
        f.store(zero, @rec, 16)
        f.store(f.iconst("i64", @count), @rec, 24)
        @count.times { |i| f.store(i.zero? ? f.args[0] : zero, @rec, HEADER + (8 * i)) }
        f.store(@rec, @top, region: :task)
        @loops = 0
        statements(3)
        leave(value) unless f.terminated?
        f
      end

      def leave(v)
        @f.store(@prev, @top, region: :task)
        @f.ret(v)
      end

      def statements(depth)
        @rng.rand(2..5).times do
          statement(depth)
          return if @f.terminated?
        end
      end

      def statement(depth)
        case @rng.rand(depth.zero? ? 7 : 11)
        when 0, 1, 2 then @f.store(value, @rec, slot(@rng.rand(SLOTS)))
        when 3 then @f.store(@f.iconst("i64", @rng.rand(100)), @rec, 8)
        when 4 then @f.store(@f.call_val(@f.callee("observe", [], "i64", effects: E::ALL)), @rec, slot(@rng.rand(SLOTS)))
        when 5
          k = @rng.rand(1..(SLOTS - 2))
          at = @f.iadd(@rec, @f.iconst("i64", slot(k)))
          @f.store(@f.call_val(@f.callee("take", ["i64"], "i64", effects: @rng.rand(2).zero? ? E::REGIONS : E::ALL), [at]), @rec, slot(0))
        when 6 then @f.store(@f.fetch("i64", @rec, 16), @rec, slot(@rng.rand(SLOTS)))
        when 7, 8, 9 then branch(depth - 1)
        else loop_of(depth - 1)
        end
      end

      def branch(depth)
        yes, no, done = @f.label, @f.label, @f.label
        @f.cold(yes) if @rng.rand(3).zero?
        @f.brif(@f.icmp(%w[eq ne slt ult].sample(random: @rng), value, value), yes, no)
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
        return if @loops > 2

        at = slot(SLOTS + @loops)
        @loops += 1
        @f.store(@f.iconst("i64", 0), @rec, at)
        head, body, out = @f.label, @f.label, @f.label
        @f.jump(head)
        @f.switch(head)
        @f.brif(@f.icmp("slt", @f.fetch("i64", @rec, at), @f.iconst("i64", @rng.rand(1..3))), body, out)
        @f.switch(body)
        statements(depth)
        unless @f.terminated?
          @f.store(@f.iadd(@f.fetch("i64", @rec, at), @f.iconst("i64", 1)), @rec, at)
          @f.jump(head)
        end
        @f.switch(out)
      end

      def slot(i) = HEADER + (8 * i)

      def value
        case @rng.rand(6)
        when 0 then @f.args[@rng.rand(2)]
        when 1 then @f.iconst("i64", @rng.rand(4))
        when 2, 3, 4 then @f.fetch("i64", @rec, slot(@rng.rand(SLOTS)))
        else @f.iadd(value, value)
        end
      end
    end
  end
end
