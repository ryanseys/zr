# frozen_string_literal: true

require_relative "../../lib/zr/machine/host/boot"

# The kernel's Values for ruby's objects and back, for the unit tests that run
# the kernel on CRuby (Zr::Machine::Host::Boot). A test gives its kernel as `@k`.
module KernelValues
  ENCODINGS = { Encoding::BINARY => 0, Encoding::UTF_8 => 1, Encoding::US_ASCII => 2 }.freeze
  MEMORY = Zr::Machine::Host::Memory

  # A kernel with the first file of the core library, the methods that all
  # others need (core/basic.rb): `nil.to_s`, `Float#eql?` and their like.
  def self.basic_kernel
    require_relative "../../lib/zr/machine/host/walk"
    boot = Zr::Machine::Host::Boot.new
    target = Zr::Target.default
    path = Zr::RuntimeSources.for(target).core_files.first
    hir = Zr::Hir.build(File.read(path), path, Zr::BuildOptions.new(target: target), program: false)
    unit = Zr::Machine::Host::Walk::Unit.new(path, true, hir.units, nil, true)
    Zr::Machine::Host::Walk.new(boot).send(:toplevel, hir, unit, boot.kern::KIND_MAIN)
    boot.kern
  end

  private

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
    when @k::QTRUE then true
    else
      if @k.zr_fixnum_p(v) then @k.zr_fix2long(v)
      elsif @k.zr_float_p(v) then @k.zr_float_value(v)
      elsif @k.zr_symbol_p(v) then read_text(@k.zr_symbol_name_ptr(@k.zr_sym2id(v)), @k.zr_symbol_name_len(@k.zr_sym2id(v))).to_sym
      elsif @k.zr_big_p(v) then object(@k.zr_big_to_s(v, 10)).to_i
      elsif @k.zr_cell_p(v, @k::T_ARRAY) then Array.new(@k::RArray[v].len) { |i| object(@k.zr_ary_at(v, i)) }
      else read_text(@k::RString[v].ptr, @k::RString[v].len).force_encoding(ENCODINGS.key(@k.zr_str_encoding_index(v)))
      end
    end
  end

  def read_text(at, bytes) = MEMORY.read(at, bytes).force_encoding(Encoding::UTF_8)
  def copy(s) = @k::Libc.malloc(s.bytesize + 16).tap { |p| MEMORY.write(p, s.b) }
end
