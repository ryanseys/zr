# frozen_string_literal: true

require "test_helper"
require_relative "../support/fact_check"
require_relative "../support/random_ir"
require_relative "../support/version_programs"
require_relative "../../lib/zr/machine/host/boot"
require_relative "../../lib/zr/obj/jit"

# `IR::Passes::Versions` gives the fast ways through a function code of their
# own, without the tests that are decided there. Random programs must do the
# same with it, and what it knows must be true in each run.
class VersionsTest < Minitest::Test
  Passes = Zr::IR::Passes
  Facts = Passes::Versions::Facts
  Programs = Zr::Test::VersionPrograms
  E = Zr::IR::Effects

  # A function of the code of Ruby.
  def function(params, ret = "i64", tagged: true)
    f = Zr::IR::Function.new("f", params, ret)
    f.tagged = tagged
    @zero = f.iconst("i64", 0)
    @one = f.iconst("i64", 1)
    yield f, *f.args
    f
  end

  def versions(f)
    Passes::Versions.run(f)
    Zr::IR::Verify.check(f, strict: true)
  end

  def small(f, v) = f.icmp("ne", f.band(v, @one), @zero)

  # An operator: a test of `v`, and a slow path that comes back.
  def operator(f, v, effects: E::ALL)
    fast = f.label
    slow = f.cold(f.label)
    join, (out,) = f.block(["i64"])
    f.brif(small(f, v), fast, slow)
    f.switch(slow)
    f.jump(join, [f.call_val(f.callee("other", ["i64"], "i64", effects: effects), [v])])
    f.switch(fast)
    f.jump(join, [f.bor(f.isub(v, @one), @one)])
    f.switch(join)
    out
  end

  # The number of tests on the way that takes the first side of each branch.
  def tests(f)
    count = 0
    b = f.entry_block
    seen = {} #: Hash[String, bool]
    until b.nil? || seen[b.name]
      seen[b.name] = true
      last = b.insts.last
      count += 1 if last.op == :brif
      b = last.targets && f.block_named(last.targets[0][0])
    end
    count
  end

  # Whether each loop has one way in.
  def reducible?(f)
    at = f.analysis.rpo.each_with_index.to_h { |b, n| [b.name, n] }
    f.analysis.rpo.all? do |b|
      (b.insts.last.targets || []).all? { |to, _| at.fetch(to) > at.fetch(b.name) || f.analysis.dominates?(to, b.name) }
    end
  end

  # --- what the pass does ---------------------------------------------

  def test_a_fast_way_tests_a_value_one_time
    build = lambda do |f, x|
      3.times { operator(f, x) }
      f.ret(x)
    end
    f = function(["i64"], &build)

    assert_equal 3, tests(f)
    assert_equal 1, tests(versions(f))
    assert_operator f.blocks.count(&:rejoined), :>, 0
  end

  # Of the two values that a join gives to the later code, the first one is
  # known to be a small Integer.
  def test_a_fact_goes_to_the_parameter_of_its_argument
    f = function(%w[i64 i64]) do |f, x, y|
      join, params = f.block(%w[i64 i64])
      one, two, no = f.label, f.label, f.cold(f.label)
      f.brif(small(f, x), one, no)
      f.switch(one)
      f.brif(f.icmp("eq", y, @zero), two, also = f.label)
      [two, also].each do |side|
        f.switch(side)
        f.jump(join, [x, y])
      end
      f.switch(join)
      params.each do |v|
        yes = f.label
        f.brif(small(f, v), yes, no)
        f.switch(yes)
      end
      f.ret(x)
      f.switch(no)
      f.ret(y)
      @params = params
    end
    versions(f)
    insts = f.blocks.flat_map(&:insts)
    tested = insts.filter_map { |i| i.args[0] if i.op == :icmp && i.cond == "ne" }
    masked = insts.filter_map { |i| i.args[0] if i.op == :band && tested.include?(i.results[0]) }

    refute_includes masked, @params[0]
    assert_includes masked, @params[1]
  end

  # The kernel has words that look like a pointer to a cell.
  def test_the_pass_leaves_other_code_as_it_is
    f = function(["i64"], tagged: false) do |f, x|
      3.times { operator(f, x) }
      f.ret(x)
    end

    assert_equal 3, tests(versions(f))
  end

  # The gates are a word of the memory. A call that can write it ends what
  # is known of it, and a call that cannot does not.
  def test_what_a_call_can_change_is_tested_again
    count = lambda do |effects|
      f = function(["i64"]) do |f, x|
        2.times do
          open, closed = f.label, f.cold(f.label)
          f.brif(f.icmp("eq", f.band(f.gates, @one), @zero), open, closed)
          f.switch(closed)
          f.ret(@zero)
          f.switch(open)
          f.call(f.callee("other", ["i64"], nil, effects: effects), [x])
        end
        f.ret(x)
      end
      tests(versions(f))
    end

    assert_equal 1, count.call(0)
    assert_equal 2, count.call(E::ALL)
  end

  # `while i < n; i += 1; end`, with tests of `i`, of `n` and of the cell `o`.
  def loop_with_tests
    function(%w[i64 i64 i64]) do |f, i0, n, o|
      head, (i,) = f.block(["i64"])
      body, done = f.label, f.label
      slow = f.cold(f.label)
      f.jump(head, [i0])
      f.switch(head)
      both = f.label
      f.brif(small(f, f.band(i, n)), both, slow)
      f.switch(both)
      f.brif(f.icmp("slt", i, n), body, done)
      f.switch(body)
      cell, listed = f.label, f.label
      f.brif(f.band(f.icmp("eq", f.band(o, f.iconst("i64", 7)), @zero), f.icmp("ugt", o, f.iconst("i64", 4))), cell, slow)
      f.switch(cell)
      f.brif(f.icmp("eq", f.fetch("i64", o, 8, region: :heap), f.iconst("i64", 64)), listed, slow)
      f.switch(listed)
      f.jump(head, [f.bor(f.isub(f.iadd(i, f.iconst("i64", 3)), @one), @one)])
      f.switch(slow)
      f.ret(@zero)
      f.switch(done)
      f.ret(i)
    end
  end

  def test_a_loop_starts_with_one_test_of_what_it_needs
    f = versions(loop_with_tests)

    assert reducible?(f)
    assert_equal 1, branches(f, fast_loop(f)), "only the end of the loop"
  end

  def branches(f, l) = l.body.sum { |name| f.block_named(name).insts.count { |i| i.op == :brif } }
  def fast_loop(f) = f.analysis.loops.min_by { |l| branches(f, l) }

  # The test before a loop reads a word through a value that it knows to be a
  # cell, and never through a word that it read.
  def test_the_test_before_a_loop_follows_no_word_of_the_memory
    f = function(%w[i64 i64]) do |f, n, o|
      head, (i,) = f.block(["i64"])
      f.jump(head, [n])
      f.switch(head)
      slow, done = f.cold(f.label), f.label
      [-> { o }, -> { f.fetch("i64", o, 16, region: :fields) }].each do |word|
        v = word.call
        cell = f.label
        f.brif(f.band(f.icmp("eq", f.band(v, f.iconst("i64", 7)), @zero), f.icmp("ugt", v, f.iconst("i64", 4))), cell, slow)
        f.switch(cell)
        listed = f.label
        f.brif(f.icmp("eq", f.fetch("i64", v, 8, region: :heap), f.iconst("i64", 64)), listed, slow)
        f.switch(listed)
      end
      f.brif(f.icmp("eq", i, @zero), done, again = f.label)
      f.switch(again)
      f.jump(head, [f.isub(i, @one)])
      f.switch(slow)
      f.ret(@one)
      f.switch(done)
      f.ret(@zero)
    end
    versions(f)
    fast = fast_loop(f).header
    before = f.blocks.select { |b| b.name != fast && f.analysis.dominates?(b.name, fast) }
    read = before.flat_map(&:insts).filter_map { |i| i.args[0] if i.op == :load }

    assert_equal [f.args[1]], read.uniq
  end

  # A compare has one bit. Here an iteration goes on where another bit of it
  # is set, which is never.
  def test_no_test_before_a_loop_asks_for_a_bit_that_a_value_cannot_have
    build = lambda do |f, x, n|
      flag = f.uextend("i64", f.icmp("slt", x, n))
      head, (i,) = f.block(["i64"])
      f.jump(head, [@zero])
      f.switch(head)
      body, out, again, done = Array.new(4) { f.label }
      f.brif(f.icmp("slt", i, f.iconst("i64", 3)), body, out)
      f.switch(body)
      f.brif(f.icmp("eq", f.band(flag, f.iconst("i64", 1 << 55)), @zero), done, again)
      f.switch(done)
      f.ret(f.iconst("i64", 7))
      f.switch(again)
      f.jump(head, [f.iadd(i, @one)])
      f.switch(out)
      f.ret(i)
    end

    [[1, 2], [2, 1]].each do |args|
      f = versions(function(%w[i64 i64], &build))

      assert_equal 7, Zr::IR::Interp.new([f]).answer("f", args)
    end
  end

  # A cell can be smaller than what such a test reads, also the last one of
  # its arena, or of the data of a unit that a program compiles as it runs.
  def test_the_bytes_after_a_cell_are_there
    heap = Zr::Machine::Host::Boot.new.kern
    room = Passes::Versions::Guards::ROOM

    4.times { |size_class| assert_operator(-heap.zr_arena_bytes(size_class) % 4096, :>=, room) }
    assert_operator Zr::Obj::JIT::MARGIN, :>=, room
  end

  # --- random programs ------------------------------------------------

  def test_random_programs_do_the_same
    fewer = 0
    40.times do |seed|
      plain = Programs.new(seed).functions
      changed = Programs.new(seed).functions
      versions(changed[0])

      assert reducible?(changed[0]), "seed #{seed}"
      Programs::ARGS.each do |args|
        want, before = Programs.answer(plain, args, seed)
        got, after = Programs.answer(changed, args, seed)

        assert_equal want, got, "seed #{seed}"
        fewer += before - after
      end
    end

    assert_operator fewer, :>, 1000, "compares that did not run"
  end

  def test_random_programs_do_the_same_after_all_passes
    seeds = (100...125).to_a
    seeds.each do |seed|
      changed = Programs.new(seed).functions
      Passes.prepare(changed[0], strict: true)
      Programs::ARGS.each do |args|
        assert_equal Programs.answer(Programs.new(seed).functions, args, seed)[0], Programs.answer(changed, args, seed)[0], "seed #{seed}"
      end
    end
    functions = Zr::Test::RandomIR.functions(seeds)
    helpers = functions.drop(seeds.size)
    seeds.each_with_index do |seed, n|
      want = Zr::Test::RandomIR.answers([functions[n], *helpers], "main_#{seed}")
      versions(functions[n])

      assert_equal want, Zr::Test::RandomIR.answers([functions[n], *helpers], "main_#{seed}"), "seed #{seed}"
    end
  end

  # --- what the pass knows --------------------------------------------

  def test_facts_are_true_in_each_run
    known = Hash.new(0)
    20.times do |seed|
      functions = Programs.new(seed).functions
      Programs::ARGS.each do |args|
        run = Zr::Test::FactCheck.new(functions[0], functions.drop(1), data: Programs.data)
        Programs.call(run, args, seed)

        assert_empty run.wrong, "seed #{seed}"
        known.update(run.known) { |_, a, b| a + b }
      end
    end

    assert_operator known[:icmp], :>, 200
    assert_operator known[:load], :>, 20
  end

  # Calculations and branches on numbers of which some bits are known.
  def test_what_follows_from_facts_is_true
    known = Hash.new(0)
    600.times do |seed|
      rng = Random.new(seed)
      args = Array.new(3) { number(rng) }
      f = calculation(rng, args)
      run = Zr::Test::FactCheck.new(f, [], data: [])
      f.args.each_with_index { |v, n| run.tell(v, part(args[n], rng)) }
      run.answer("f", args)

      assert_empty run.wrong, "seed #{seed}, #{args}"
      known.update(run.known) { |_, a, b| a + b }
    end

    assert_operator known.size, :>=, 10, known.inspect
  end

  NUMBERS = [0, 1, 2, 3, 4, 5, 7, 8, 20, 36, 255, 256, 1 << 59, 1 << 60, (1 << 60) - 1, 1 << 61, 1 << 63, (1 << 63) - 1,
             (1 << 64) - 1, (1 << 64) - 8].freeze

  def number(rng) = rng.rand(3).zero? ? rng.rand(1 << 64) : NUMBERS.fetch(rng.rand(NUMBERS.size))

  # A fact about the number `n` that does not say all of it.
  def part(n, rng)
    return Facts.number(n) if rng.rand(6).zero?

    seen = rng.rand(2).zero? ? rng.rand(1 << 60) : (1 << rng.rand(1..60)) - 1
    zero = rng.rand(2).zero? ? Facts::NONZERO : 0
    set = n & seen & Facts::LOW
    # A word with a bit set is not zero.
    [set | (n.zero? ? 0 : zero | (set.zero? ? 0 : Facts::NONZERO)), (~n & seen & Facts::LOW) | (n.zero? ? zero : 0), nil]
  end

  # `args` are the arguments of the run, for compares that are nearly equal.
  def calculation(rng, args)
    function(%w[i64 i64 i64]) do |f, *words|
      flags = [f.icmp("eq", words[0], words[1])]
      near = ->(k) { f.iconst("i64", (args.fetch(k) + rng.rand(-1..1)) % (1 << 64)) }
      word = lambda do
        case rng.rand(6)
        when 0 then f.iconst("i64", number(rng))
        when 1 then near.call(rng.rand(3))
        else words.fetch(rng.rand(words.size))
        end
      end
      12.times do
        case rng.rand(8)
        when 0 then words << f.iadd(word.call, word.call)
        when 1 then words << f.isub(word.call, word.call)
        when 2 then words << f.band(word.call, word.call)
        when 3 then words << f.bor(word.call, word.call)
        when 4 then words << f.csel(flags.fetch(rng.rand(flags.size)), word.call, word.call)
        when 5
          sum, over = [:sadd, :ssub].fetch(rng.rand(2)) == :sadd ? f.sadd_overflow(word.call, word.call) : f.ssub_overflow(word.call, word.call)
          words << sum
          flags << over
        when 6
          narrow = f.ireduce("i32", word.call)
          words << f.uextend("i64", narrow)
        else
          k = rng.rand(3)
          one, other = rng.rand(2).zero? ? [words.fetch(k), near.call(k)] : [word.call, word.call]
          flags << f.icmp(%w[eq ne ult uge ugt ule slt sge].fetch(rng.rand(8)), one, other)
          flags << (rng.rand(2).zero? ? f.band(flags[-1], flags[-2]) : f.bor(flags[-1], flags[-2]))
          yes, no, join = Array.new(3) { f.label }
          f.brif(flags.last, yes, no)
          [yes, no].each do |side|
            f.switch(side)
            f.jump(join)
          end
          f.switch(join)
        end
      end
      f.ret(words.last)
    end
  end
end
