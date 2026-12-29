# frozen_string_literal: true

require "test_helper"
require_relative "../../lib/zr/machine/host/boot"

# The kernel's loops that do the work of a core method for plain operands
# (array_walk.rb, array_join.rb, char_sets.rb, pack.rb and format.rb), on
# CRuby, against ruby's own methods with the same random operands. A loop
# answers nil or false for a case that it leaves to the core library, whose
# results the programs in test/programs/core check.
class KernelLoopsTest < Minitest::Test
  LETTERS = [*"a".."f", "-", "^", "\\", "0", "9", "Z", "[", "`", "{", "@", " "].freeze
  WIDE = %w[é 日 𝄞].freeze
  FLOATS = [1.5, -0.0, 0.0, 0.5, 2.5, 2.25, 0.125, -7.0, 1e300, -1e300, 5e-324, 0.05, 1.005, 2.675, 999.95, 1e22, 123_456_789.125,
            Float::INFINITY, -Float::INFINITY, Float::NAN].freeze
  EDGES = [0, 1, -1, 127, 128, 255, 256, -129, 65_535, 2**31, -(2**31) - 1, 2**32, (2**62) - 1, 2**62, -(2**62) - 1, 2**63, (2**64) - 1,
           -(2**63)].freeze

  def setup
    # One boot of the runtime serves all tests.
    @k = Zr::Session.current.memo(:kernel_loops_test) { Zr::Machine::Host::Boot.new }.kern
    @k::Heap[@k.zr_heap].disabled = 1
    @random = Random.new(41)
    @cases = @left = 0
  end

  def test_character_sets_and_case_maps
    120.times do
      s = text(20)
      from, to, *sets = Array.new(4) { ascii(6).force_encoding(s.encoding) }
      sets.pop(rand(2))
      agree("#{s.inspect}.tr(#{from.inspect}, #{to.inspect})", @k.zr_str_tr_set(*values(s, from, to, false))) { s.dup.tr!(from, to) || false }
      agree("#{s.inspect}.tr_s(#{from.inspect}, #{to.inspect})", @k.zr_str_tr_set(*values(s, from, to, true))) { s.dup.tr_s!(from, to) || false }
      { count: :zr_str_count_set, delete: :zr_str_delete_set, squeeze: :zr_str_squeeze_set }.each do |name, loop|
        agree("#{s.inspect}.#{name}(*#{sets.inspect})", @k.public_send(loop, *values(s, sets))) { s.public_send(name, *sets) }
      end
      %i[upcase downcase swapcase capitalize].each.with_index(1) do |name, how|
        agree("#{s.inspect}.#{name}", @k.zr_str_case_plain(*values(s, how))) { s.public_send(name) }
      end
    end

    assert_most_done
  end

  # The core library itself answers for an empty Array.
  def test_sums_extremes_and_searches
    200.times do
      whole = rand(3) == 0
      list = Array.new(1 + rand(8)) { whole || rand(2) == 0 ? integer : pick([*FLOATS, 3, -4]) }
      first = pick([0, 1.5, -0.0, 7])
      agree("#{list}.sum(#{first})", @k.zr_ary_sum_plain(*values(list, first))) { list.sum(first) }
      next if list.any? { |x| x.is_a?(Float) && x.nan? }

      # rubocop:disable-next Performance/Sum -- sum makes up for the rounding of the Floats, and inject does not
      agree("#{list}.inject(#{first}, :+)", @k.zr_ary_add_plain(*values(list, first, 0))) { list.inject(first, :+) }
      list = Array.new(1 + rand(5)) { text(4) } if rand(3) == 0
      one = pick([*list, 1, 2.25, "ab"])
      agree("#{list}.max", @k.zr_ary_max_m(value(list))) { list.max }
      agree("#{list}.min", @k.zr_ary_min_m(value(list))) { list.min }
      agree("#{list}.index(#{one.inspect})", @k.zr_ary_find_equal(*values(list, one, 0))) { list.index(one) }
      agree("#{list}.count(#{one.inspect})", @k.zr_ary_count_equal(*values(list, one))) { list.count(one) }
    end

    assert_most_done
  end

  def test_join
    250.times do
      list = Array.new(1 + rand(5)) { pick([text(12), text(3), integer, :sym, :é, nil, true, 1.5]) }
      by = pick([nil, "", ",", "é", text(2)])
      agree("#{list}.join(#{by.inspect})", @k.zr_ary_join_plain(*values(list, by))) { list.join(by) }
    end

    assert_most_done
  end

  NUMBERS = %w[C c S s L l q Q n N v V l> s< i! U d E G f e g].freeze
  TEXTS = %w[a A Z H h B b m].freeze

  def test_pack_and_unpack
    250.times do
      parts = Array.new(1 + rand(3)) { pick([NUMBERS, NUMBERS, TEXTS]).then { |kind| "#{pick(kind)}#{pick(["", "3", "*"]) if kind == TEXTS}" } }
      items = parts.map { |d| TEXTS.include?(d[0]) ? text(9) : pick("dEGfeg".include?(d[0]) ? FLOATS : [d == "U" ? rand(0x3000) : integer]) }
      template = parts.join(pick(["", " "]))
      agree("#{items}.pack(#{template.inspect})", @k.zr_pack_plain(*values(items, template, nil))) { items.pack(template) }
      s = rand(2) == 0 ? @random.bytes(rand(30)) : text(9)
      template = Array.new(1 + rand(3)) { "#{pick([*NUMBERS, *TEXTS, "x", "@", "w"])}#{pick(["", "2", "*"])}" }.join
      agree("#{s.inspect}.unpack(#{template.inspect})", @k.zr_unpack_plain(*values(s, template, 0, false))) { s.unpack(template) }
      agree("#{s.inspect}.unpack1(#{template.inspect})", @k.zr_unpack_plain(*values(s, template, 0, true))) { s.unpack1(template) }
    end

    assert_most_done
  end

  def test_format
    400.times do
      list = []
      template = Array.new(1 + rand(3)) do
        kind, arg = pick([["s", pick([text(5), :sym, nil, integer])], ["d", integer], ["d", pick([1.5, -7.0])], [pick(%w[x X o b]), rand(512) - 256],
                          ["f", real], ["f", real], [pick(%w[e g G]), real], ["c", pick(["x", 65])]])
        list << arg
        width = pick(["", rand(1..12)])
        precision = pick(["", ".#{rand(3)}", ".#{rand(9)}"])
        "#{text(3).delete("%")}%#{pick(["", "", "-", "+", "0", "#", " 0"])}#{width}#{precision}#{kind}"
      end.join
      agree("format(#{template.inspect}, *#{list})", @k.zr_format_args(value([template, *list]))) { format(template, *list) }
    end

    assert_most_done
  end

  private

  # The answer of the kernel is ruby's, if it has one: a Value that means
  # "not here" (nil or false) may stand for any result of ruby.
  def agree(call, answer)
    want = begin
      yield
    rescue StandardError => e
      e.class
    end
    @cases += 1
    got = object(answer)
    return if same(got) == same(want)

    assert_includes [nil, false], got, "#{call}: ruby gives #{want.inspect}"
    @left += 1
  end

  # A loop that answers "not here" for many cases would hide its mistakes.
  def assert_most_done = assert_operator(@left, :<, @cases / 4, "cases that the kernel left to the core library")

  def rand(...) = @random.rand(...)
  def pick(list) = list.sample(random: @random)
  def ascii(max) = Array.new(rand(max)) { pick(LETTERS) }.join
  def integer = pick([rand(-9..9), rand(-9..9), pick(EDGES), rand(-(2**62)...(2**62))])
  def real = pick([pick(FLOATS), rand(-100.0..100.0), rand(100_000) / 1000.0, (rand(100_000) + 0.5) / (10**rand(6)), rand * (10.0**rand(-12..18))])

  # ASCII in one of three encodings, or UTF-8 text with longer characters.
  def text(max)
    return Array.new(rand(max)) { rand(4) == 0 ? pick(WIDE) : pick(LETTERS) }.join if rand(2) == 0

    ascii(max).force_encoding(pick([Encoding::UTF_8, Encoding::UTF_8, Encoding::BINARY, Encoding::US_ASCII]))
  end

  # A NaN is not equal to itself, and 0.0 is equal to -0.0 and to 0.
  def same(x)
    case x
    when Float then [x].pack("G")
    when String then [x, x.encoding]
    when Array then x.map { |y| same(y) }
    else [x]
    end
  end

  ENCODINGS = { Encoding::BINARY => 0, Encoding::UTF_8 => 1, Encoding::US_ASCII => 2 }.freeze
  MEMORY = Zr::Machine::Host::Memory

  def values(*list) = list.map { |x| value(x) }

  # The kernel's Value for one of ruby's objects.
  def value(x)
    case x
    when nil then @k::QNIL
    when false then @k::QFALSE
    when true then @k::QTRUE
    when Integer then x >= 2**63 ? @k.zr_int_from_uword(x) : @k.zr_int_from_word(x)
    when Float then @k.zr_float_new(x)
    when Symbol then @k.zr_sym(@k.zr_intern_tagged(copy(x.name), x.name.bytesize, 0))
    when String then @k.zr_str_set_index(@k.zr_str_new(copy(x), x.bytesize), ENCODINGS.fetch(x.encoding))
    else @k.zr_ary_new(x.size).tap { |a| x.each { |y| @k.zr_ary_push(a, value(y)) } }
    end
  end

  # Ruby's object for a Value of the kernel.
  def object(v)
    case v
    when @k::QNIL then nil
    when @k::QFALSE then false
    else
      if @k.zr_fixnum_p(v) then @k.zr_fix2long(v)
      elsif @k.zr_float_p(v) then @k.zr_float_value(v)
      elsif @k.zr_big_p(v) then object(@k.zr_big_to_s(v, 10)).to_i
      elsif @k.zr_cell_p(v, @k::T_ARRAY) then Array.new(@k::RArray[v].len) { |i| object(@k.zr_ary_at(v, i)) }
      else MEMORY.read(@k::RString[v].ptr, @k::RString[v].len).force_encoding(ENCODINGS.key(@k.zr_str_encoding_index(v)))
      end
    end
  end

  def copy(s) = @k::Libc.malloc(s.bytesize + 16).tap { |p| MEMORY.write(p, s.b) }
end
