# frozen_string_literal: true

require_relative "../../lib/zr/ir/passes"
require_relative "../../lib/zr/obj/model"
require_relative "ir_interp"

module Zr
  module Test
    # Random functions with the tests that the lowering writes around the
    # operators of Ruby, for `IR::Passes::Versions`: is a value a small
    # Integer, is it a cell, what is its class, is a method redefined, which
    # class did a call site see. Each test has a fast path and another one,
    # which is a cold block, a less common one, or not marked. The two meet
    # again, or the other one leaves the function. Loops carry values around.
    #
    # The memory has a few cells of three classes. A LIST has a length and
    # elements. A POINT has a cell where the length is, and a number. A TEXT
    # has a word there that looks like a pointer and is none. So a test that
    # a pass puts in front of a loop must not follow a word that it cannot
    # trust: the interpreter stops a program that reads outside its memory.
    #
    # Five functions stand for the other code. Each of them changes what its
    # effects say: `other` everything, `elements` and `fields` one kind of
    # word, `fill` the call sites, and `look` nothing.
    #
    # Most operands have the type that their operator is for, so most runs
    # stay on the fast paths for a while. A pass is correct when a program
    # returns the same value and leaves the same memory.
    class VersionPrograms
      E = IR::Effects
      LIST, POINT, TEXT = (1..3).map { |n| n << 41 }
      CELLS = 6
      CELL = 64
      # The words of a cell.
      CLASS = 8
      LENGTH = 16
      NEXT = 16
      POINTER = 32
      NUMBER = 40
      FROZEN = 2048
      ROOM = 4
      SITES = 3
      EMPTY = 4
      # A number that is a pointer by its low bits.
      WILD = 1 << 40
      SIZES = { "cells" => (CELLS + 1) * CELL, "payloads" => CELLS * ROOM * 8, "sites" => SITES * 16, "zr_static_globals" => 24,
                "zr_static_gates" => 8, "state" => 8 }.freeze
      # The arguments of `main`: a number, or the cell with that place. Two
      # numbers, a list and a point, and then other ones.
      ARGS = [[3, 5, :c0, :c2], [1, 7, :c1, :c3], [21, 2**62 + 1, :c0, :c4], [3, :c1, :c2, :c0], [1, 1, :c5, :c5]].freeze

      # The interpreter, which counts the compares that run.
      class World < IR::Interp
        attr_reader :compares

        def step(frame, types, inst)
          @compares = @compares.to_i + 1 if inst.op == :icmp
          super
        end
      end

      # `[value, memory]` of `main` in `functions`, and the number of compares
      # that ran.
      def self.answer(functions, args, seed)
        world = World.new(functions, data: data)
        [call(world, args, seed), world.compares.to_i]
      end

      # The statics of the functions.
      def self.data = SIZES.map { |name, bytes| Obj::Datum.new(name, :bss, bytes) }

      # Runs `main` in the interpreter `world`, from the memory that `seed`
      # makes. Returns its value and the memory after it.
      def self.call(world, args, seed)
        at = world.instance_variable_get(:@data_at)
        start(world.memory, at, Random.new(seed))
        value = world.answer("main", args.map { |a| a.is_a?(Symbol) ? at.fetch("cells") + (CELL * a[1].to_i) : a })
        [value, SIZES.map { |name, bytes| world.memory.slice(at.fetch(name), bytes) }]
      end

      # Fills the memory before a run.
      def self.start(memory, at, rng)
        cells = at.fetch("cells")
        number = -> { (rng.rand(4) * 2) + 1 }
        CELLS.times do |k|
          klass = [LIST, LIST, POINT, POINT, TEXT].fetch(k) { [LIST, POINT, TEXT].fetch(rng.rand(3)) }
          second = { LIST => ROOM - (rng.rand(4) / 3), POINT => cells + (CELL * rng.rand(4)), TEXT => WILD }.fetch(klass)
          payload = at.fetch("payloads") + (ROOM * 8 * k)
          words = { 0 => rng.rand(5).zero? ? FROZEN : 7, CLASS => klass, LENGTH => second, POINTER => payload, NUMBER => number.call }
          words.each { |off, v| memory.write(cells + (CELL * k) + off, 8, v) }
          ROOM.times { |j| memory.write(payload + (8 * j), 8, rng.rand(12).zero? ? cells : number.call) }
        end
        [LIST, POINT, TEXT].each_with_index { |klass, n| memory.write(at.fetch("zr_static_globals") + (8 * n), 8, klass) }
        SITES.times do |n|
          memory.write(at.fetch("sites") + (16 * n), 8, rng.rand(4).zero? ? 0 : POINT)
          memory.write(at.fetch("sites") + (16 * n) + 8, 8, 1)
        end
        memory.write(at.fetch("state"), 8, rng.rand(1 << 60))
      end

      # `size` is the number of statements of `main`.
      def initialize(seed, size: 10)
        @rng = Random.new(seed)
        @size = size
      end

      def functions = [main, look, elements, fields, fill, other]

      private

      # --- the other code -------------------------------------------------

      # The next number of the row that the other code takes its decisions
      # from.
      def advance(f, v)
        state = f.symbol_addr(f.symbol("state"))
        s = f.iadd(f.imul(f.iadd(f.fetch("i64", state), v), f.iconst("i64", 0x5851_F42D_4C95_7F2D)), f.iconst("i64", 0x1405_7B7E_F767_814F))
        f.store(s, state)
        s
      end

      # `count` bits of `s`.
      def bits(f, s, at, count) = f.band(f.ushr(s, f.iconst("i64", at)), f.iconst("i64", (1 << count) - 1))

      def zero?(f, v) = f.icmp("eq", v, f.iconst("i64", 0))

      # The cell number `n`, for an `n` of three bits.
      def cell(f, n)
        k = f.csel(f.icmp("ult", n, f.iconst("i64", CELLS)), n, f.iconst("i64", 0))
        f.iadd(f.symbol_addr(f.symbol("cells")), f.ishl(k, f.iconst("i64", 6)))
      end

      # A Value: most are small Integers.
      def a_value(f, s)
        number = f.bor(f.ishl(bits(f, s, 40, 2), f.iconst("i64", 1)), f.iconst("i64", 1))
        kind = bits(f, s, 43, 4)
        some = f.csel(zero?(f, kind), cell(f, bits(f, s, 47, 3)), number)
        f.csel(f.icmp("eq", kind, f.iconst("i64", 1)), f.iconst("i64", EMPTY), some)
      end

      def look
        f = IR::Function.new("look", ["i64"], "i64")
        f.ret(a_value(f, f.imul(f.iadd(f.args[0], f.iconst("i64", 77)), f.iconst("i64", 0x5851_F42D_4C95_7F2D))))
        f
      end

      # A Value for a word of the memory: one in four is no small Integer.
      def a_word(f, s)
        f.csel(zero?(f, bits(f, s, 11, 2)), cell(f, bits(f, s, 14, 3)), a_value(f, s))
      end

      # Writes `v` into the element that `s` names.
      def write_element(f, s, v)
        payload = f.fetch("i64", cell(f, bits(f, s, 20, 1)), POINTER)
        f.store(v, f.iadd(payload, f.ishl(bits(f, s, 23, 2), f.iconst("i64", 3))))
      end

      # Writes `v` into the second or the third cell, as its number, and
      # another cell beside it when it is a POINT.
      def write_field(f, s, v)
        cell = cell(f, f.iadd(bits(f, s, 25, 1), f.iconst("i64", 2)))
        f.store(v, cell, NUMBER)
        point = f.icmp("eq", f.fetch("i64", cell, CLASS), f.iconst("i64", POINT))
        f.store(f.csel(point, cell(f, bits(f, s, 29, 3)), f.fetch("i64", cell, NEXT)), cell, NEXT)
      end

      def elements
        f = IR::Function.new("elements", ["i64"], "i64")
        s = advance(f, f.args[0])
        write_element(f, s, a_word(f, s))
        f.ret(a_value(f, f.ushr(s, f.iconst("i64", 7))))
        f
      end

      def fields
        f = IR::Function.new("fields", ["i64"], "i64")
        s = advance(f, f.args[0])
        write_field(f, s, a_word(f, s))
        f.ret(a_value(f, f.ushr(s, f.iconst("i64", 7))))
        f
      end

      # Puts the class of a receiver into its call site.
      def fill
        f = IR::Function.new("fill", %w[i64 i64], "i64")
        site, v = f.args
        found, other = f.label, f.label
        f.brif(cellp(f, v), found, other)
        f.switch(found)
        klass = f.fetch("i64", v, CLASS)
        f.store(klass, site)
        f.store(f.uextend("i64", f.icmp("eq", klass, f.iconst("i64", POINT))), site, 8)
        f.ret(f.iconst("i64", 7))
        f.switch(other)
        f.ret(f.iconst("i64", EMPTY))
        f
      end

      # Changes elements and fields, and now and then the class of a cell with
      # its length, what a call site knows, and the gates.
      def other
        f = IR::Function.new("other", ["i64"], "i64")
        s = advance(f, f.args[0])
        write_element(f, s, a_word(f, s))
        write_field(f, s, a_word(f, f.ushr(s, f.iconst("i64", 3))))
        cell = cell(f, bits(f, s, 28, 3))
        rare = zero?(f, bits(f, s, 31, 2))
        list, point, text = [LIST, POINT, TEXT].map { |n| f.iconst("i64", n) }
        which = bits(f, s, 33, 2)
        klass = f.csel(zero?(f, which), text, f.csel(f.icmp("eq", which, f.iconst("i64", 1)), point, list))
        second = f.csel(f.icmp("eq", klass, text), f.iconst("i64", WILD), bits(f, s, 35, 2))
        second = f.csel(f.icmp("eq", klass, point), cell(f, bits(f, s, 35, 3)), second)
        f.store(f.csel(rare, klass, f.fetch("i64", cell, CLASS)), cell, CLASS)
        f.store(f.csel(rare, second, f.fetch("i64", cell, LENGTH)), cell, LENGTH)
        site = f.iadd(f.symbol_addr(f.symbol("sites")), f.ishl(bits(f, s, 44, 1), f.iconst("i64", 4)))
        f.store(f.csel(zero?(f, bits(f, s, 45, 1)), list, f.fetch("i64", site)), site)
        gates = f.symbol_addr(f.symbol("zr_static_gates"))
        flip = f.csel(zero?(f, bits(f, s, 38, 3)), f.ishl(f.iconst("i64", 1), bits(f, s, 41, 2)), f.iconst("i64", 0))
        word = f.bxor(f.fetch("i64", gates), flip)
        f.store(word, gates)
        f.gates_set(word)
        f.ret(a_value(f, f.ushr(s, f.iconst("i64", 9))))
        f
      end

      # --- main -----------------------------------------------------------

      def main
        @f = IR::Function.new("main", %w[i64 i64 i64 i64], "i64")
        @f.tagged = true
        a, b, list, point = @f.args
        # The values in play, by the type that most runs give them.
        @pool = { number: [a, b], list: [list], point: [point] }
        @loops = []
        @later = []
        body(@size, 0)
        @f.ret(@pool.values.flat_map { |list| list.last(3) }.reduce { |x, y| @f.iadd(@f.imul(x, @f.iconst("i64", 31)), y) })
        @later.each do |label, code|
          @f.switch(label)
          code.call
        end
        @f
      end

      def chance?(part) = @rng.rand < part

      # A Value that most runs give the type `type`: one of the last, or the
      # first.
      def value(type)
        return @f.iconst("i64", (@rng.rand(4) * 2) + 1) if type == :number && chance?(0.2)

        type = @pool.keys.sample(random: @rng) if chance?(0.03)
        list = @pool.fetch(type)
        chance?(0.5) ? list.last(2).sample(random: @rng) : list.sample(random: @rng)
      end

      def add(type, v) = @pool.fetch(type) << v

      def call(name, *args)
        regions = { "look" => [], "elements" => %i[malloc statics], "fields" => %i[fields statics], "fill" => %i[sites] }[name]
        effects = regions ? regions.sum { |region| E.bit(region) } : E::ALL
        @f.call_val(@f.callee(name, args.map { "i64" }, "i64", effects: effects), args)
      end

      def other_code(v) = call(%w[look elements fields other].fetch(@rng.rand(4)), v)

      # Runs the block with a copy of the values in play: those that it adds do
      # not dominate what follows.
      def scoped
        was = @pool
        @pool = was.transform_values(&:dup)
        yield
      ensure
        @pool = was
      end

      def body(count, depth)
        while count.positive?
          count -= 1
          case @rng.rand(depth < 3 ? 36 : 28)
          when 0..5 then add(:number, plus(value(:number), value(:number)))
          when 6..11 then add(:number, element(value(:list), index))
          when 12, 13 then change_element(value(:list), index, value(:number))
          when 14..16 then add(:number, field(value(:point), NUMBER))
          when 17, 18 then add(%i[list point].fetch(@rng.rand(2)), field(value(:point), NEXT))
          when 19, 20 then change_field(value(:point), value(:number))
          when 21 then add(:list, push(value(:list), value(:number)))
          when 22, 23 then add(:number, other_code(value(:number)))
          when 24, 25, 26 then add(:number, twice(value(:list), index, value(:point)))
          when 27 then jump_out
          when 28..30 then count -= branch(count / 2, depth)
          else count -= around(count / 2, depth)
          end
        end
      end

      # A label of a path that is not the fast one.
      def beside
        label = @f.label
        case @rng.rand(4)
        when 0, 1 then @f.cold(label)
        when 2 then @f.aside(label)
        else label
        end
      end

      # Goes on where `condition` holds, and goes to `slow` where not.
      def need(condition, slow)
        go = @f.label
        @f.brif(condition, go, slow)
        @f.switch(go)
      end

      def cellp(f, v)
        f.band(f.icmp("eq", f.band(v, f.iconst("i64", 7)), f.iconst("i64", 0)), f.icmp("ugt", v, f.iconst("i64", 4)))
      end

      def small(*values)
        one = @f.iconst("i64", 1)
        @f.icmp("ne", @f.band(values.reduce { |a, b| @f.band(a, b) }, one), @f.iconst("i64", 0))
      end

      def closed(gate) = @f.icmp("eq", @f.band(@f.gates, @f.iconst("i64", 1 << gate)), @f.iconst("i64", 0))

      def truth(v) = @f.icmp("ne", @f.band(v, @f.iconst("i64", -5)), @f.iconst("i64", 0))

      # Tests `conditions`, one after the other or joined.
      def needs(slow, *conditions)
        return need(conditions.map(&:call).reduce { |a, b| @f.band(a, b) }, slow) if chance?(0.4)

        conditions.each { |condition| need(condition.call, slow) }
      end

      # Writes the block `label` when the rest of the function is there.
      def elsewhere(label, &code) = @later << [label, code]

      # An operator: the block gives the result of its fast path, and gets the
      # label for operands that it is not for. The slow path calls other code,
      # and then it comes back with the result, or it leaves the function.
      def operator(*operands)
        slow = beside
        v = yield slow
        if chance?(0.25)
          elsewhere(slow) { @f.ret(other_code(operands.sample(random: @rng))) }
          return v
        end

        out, (r,) = @f.block(["i64"])
        @f.jump(out, [v])
        @f.switch(slow)
        got = other_code(operands.sample(random: @rng))
        if chance?(0.2)
          gone = @f.cold(@f.label)
          need(@f.icmp("ne", got, @f.iconst("i64", EMPTY)), gone)
          elsewhere(gone) { @f.ret(got) }
        end
        @f.jump(out, [got])
        @f.switch(out)
        r
      end

      def plus(a, b)
        operator(a, b) do |slow|
          needs(slow, -> { small(a, b) }, -> { closed(0) })
          c = @f.isub(b, @f.iconst("i64", 1))
          v, over = chance?(0.7) ? @f.sadd_overflow(a, c) : @f.ssub_overflow(a, c)
          need(@f.icmp("eq", over, @f.iconst("i8", 0)), slow)
          v
        end
      end

      # A small Integer that is a place of a LIST, when its operand is one.
      def index
        return value(:number) if chance?(0.2)

        @f.bor(@f.band(value(:number), @f.iconst("i64", 7)), @f.iconst("i64", 1))
      end

      def klass?(v, n)
        want = @f.fetch("i64", @f.symbol_addr(@f.symbol("zr_static_globals")), 8 * n, region: :fixed)
        @f.icmp("eq", @f.fetch("i64", v, CLASS, region: :heap), want)
      end

      # The address of the element `i` of `a`, when it has one.
      def place(a, i, slow)
        need(cellp(@f, a), slow)
        needs(slow, -> { klass?(a, 0) }, -> { closed(1) })
        need(small(i), slow)
        n = @f.sshr(i, @f.iconst("i64", 1))
        need(@f.icmp("ult", n, @f.fetch("i64", a, LENGTH, region: :heap)), slow)
        @f.iadd(@f.fetch("i64", a, POINTER, region: :heap), @f.ishl(n, @f.iconst("i64", 3)))
      end

      def element(a, i) = operator(a, i) { |slow| @f.fetch("i64", place(a, i, slow), 0, region: :malloc) }

      def thawed(a) = @f.icmp("eq", @f.band(@f.fetch("i64", a, 0, region: :heap), @f.iconst("i64", FROZEN)), @f.iconst("i64", 0))

      def change_element(a, i, v)
        operator(a, i) do |slow|
          at = place(a, i, slow)
          need(thawed(a), slow)
          @f.store(v, at, 0, region: :malloc)
          v
        end
      end

      # Adds `v` to the end, or starts again at the front.
      def push(a, v)
        operator(a) do |slow|
          need(cellp(@f, a), slow)
          needs(slow, -> { klass?(a, 0) }, -> { thawed(a) })
          n = @f.fetch("i64", a, LENGTH, region: :heap)
          at = @f.csel(@f.icmp("ult", n, @f.iconst("i64", ROOM)), n, @f.iconst("i64", 0))
          @f.store(v, @f.iadd(@f.fetch("i64", a, POINTER, region: :heap), @f.ishl(at, @f.iconst("i64", 3))), 0, region: :malloc)
          @f.store(@f.iadd(at, @f.iconst("i64", 1)), a, LENGTH, region: :heap)
          a
        end
      end

      # Tests a word of the memory, calls other code or changes it, and tests
      # the word again.
      def twice(a, i, o)
        operator(a, i, o) do |slow|
          at = place(a, i, slow)
          known(o, slow)
          read = [-> { @f.fetch("i64", at, 0, region: :malloc) }, -> { @f.fetch("i64", o, NUMBER, region: :fields) }].fetch(@rng.rand(2))
          seen = -> { @f.icmp("eq", @f.fetch("i64", @f.symbol_addr(@f.symbol("sites")), 0, region: :sites), @f.iconst("i64", POINT)) }
          test = [-> { small(read.call) }, -> { small(read.call) }, -> { klass?(a, 0) }, -> { closed(0) }, seen].fetch(@rng.rand(5))
          need(test.call, slow)
          case @rng.rand(4)
          when 0 then @f.store(value(:list), at, 0, region: :malloc)
          when 1 then @f.store(value(:list), o, NUMBER, region: :fields)
          when 2 then call("other", i)
          else other_code(i)
          end
          need(test.call, slow)
          read.call
        end
      end

      # The address of a call site.
      def site = @f.iadd(@f.symbol_addr(@f.symbol("sites")), @f.iconst("i64", 16 * @rng.rand(SITES)))

      # Tests that `o` is what its call site knows, a POINT. A miss fills the
      # site.
      def known(o, slow)
        site = self.site
        miss = @f.cold(@f.label)
        need(cellp(@f, o), slow)
        needs(miss, -> { @f.icmp("eq", @f.fetch("i64", o, CLASS, region: :heap), @f.fetch("i64", site, 0, region: :sites)) },
              -> { @f.icmp("eq", @f.fetch("i64", site, 8, region: :sites), @f.iconst("i64", 1)) })
        elsewhere(miss) do
          call("fill", site, o)
          @f.jump(slow)
        end
      end

      def field(o, off)
        operator(o) do |slow|
          known(o, slow)
          @f.fetch("i64", o, off, region: :fields)
        end
      end

      def change_field(o, v)
        operator(o) do |slow|
          known(o, slow)
          @f.store(v, o, NUMBER, region: :fields)
          v
        end
      end

      # Goes to `yes` or to `no`, by a compare or by the truth of a value.
      def decide(yes, no)
        a = value(:number)
        return @f.brif(chance?(0.7) ? truth(a) : @f.icmp("eq", a, @f.iconst("i64", EMPTY)), yes, no) if chance?(0.3)

        b = value(:number)
        slow = beside
        needs(slow, -> { small(a, b) }, -> { closed(2) })
        @f.brif(@f.icmp(%w[slt sle sgt sge eq].fetch(@rng.rand(5)), a, b), yes, no)
        @f.switch(slow)
        @f.brif(truth(other_code(a)), yes, no)
      end

      def types = %i[number number list point]

      # Two arms and a join.
      def branch(count, depth)
        yes, no = @f.label, @f.label
        kinds = Array.new(@rng.rand(3)) { types.sample(random: @rng) }
        out, params = @f.block(kinds.map { "i64" })
        decide(yes, no)
        [yes, no].each_with_index do |arm, n|
          @f.switch(arm)
          scoped do
            body((count / 2) + n, depth + 1)
            @f.jump(out, kinds.map { |type| value(type) })
          end
        end
        @f.switch(out)
        kinds.zip(params) { |type, v| add(type, v) }
        count
      end

      # A loop of a few rounds with the values that it carries.
      def around(count, depth)
        count += 2
        kinds = Array.new(@rng.rand(1..3)) { types.sample(random: @rng) }
        head, (*carried, round) = @f.block(kinds.map { "i64" } + ["i64"])
        inside, out = @f.label, @f.label
        @f.jump(head, kinds.map { |type| value(type) } + [@f.iconst("i64", 0)])
        @f.switch(head)
        @f.brif(@f.icmp("slt", round, @f.iconst("i64", @rng.rand(2..6))), inside, out)
        @f.switch(inside)
        scoped do
          kinds.zip(carried) { |type, v| add(type, v) }
          again = lambda do
            args = kinds.zip(carried).map { |type, v| chance?(0.5) ? v : value(type) }
            @f.jump(head, args + [@f.iadd(round, @f.iconst("i64", 1))])
          end
          @loops << [again, out]
          if chance?(0.4)
            go = @f.label
            decide(go, out)
            @f.switch(go)
          end
          body(count, depth + 1)
          again.call
          @loops.pop
        end
        @f.switch(out)
        kinds.zip(carried) { |type, v| add(type, v) }
        count
      end

      # `next` or `break`, on some of the runs.
      def jump_out
        again, out = @loops.last
        return unless again

        go, on = @f.label, @f.label
        decide(go, on)
        @f.switch(go)
        chance?(0.6) ? again.call : @f.jump(out)
        @f.switch(on)
      end
    end
  end
end
