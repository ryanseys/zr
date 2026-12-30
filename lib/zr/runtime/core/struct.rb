# frozen_string_literal: true

# Struct: `Struct.new` makes a class whose instances hold one value
# per member. The names of the members are in a hidden instance variable
# of the class, and the values are in the instance, where the kernel
# keeps them (lib/zr/runtime/kernel/struct.rb). Neither shows in
# `instance_variables`.
class Struct
  include Enumerable
  Primitive.zr_undef_alloc(self)

  # The operator method names, which no setter can be made from.
  OPERATORS = %i[+ - * / % ** == != < > <= >= <=> === =~ !~ ! ~ +@ -@ << >> & | ^ `].freeze
  private_constant :OPERATORS

  class << self
    def new(*members, keyword_init: nil, &body)
      # rb_struct_s_def: a first argument that is no Symbol is the name,
      # or nil for none.
      name = members.shift unless members.empty? || members.first.is_a?(Symbol)
      keyword_init = keyword_init ? true : false unless keyword_init.nil?
      members = members.map { |m| member_name(m) }
      dup = members.find { |m| members.count(m) > 1 }
      raise ArgumentError, "duplicate member: #{dup}" if dup

      klass = Primitive.zr_class_new_m(self)
      # The members come first, where the kernel looks first
      # (zr_struct_row).
      Primitive.zr_struct_define(klass, members.freeze)
      Primitive.zr_hidden_set(klass, :__keyword_init__, keyword_init)
      # setup_struct: each member's setter is its name with `=`, which an
      # operator other than [] cannot take (rb_id_attrset).
      operator = members.find { |m| Primitive.zr_table_member_p(OPERATORS, m) }
      raise NameError.new("cannot make operator ID #{operator.inspect} attrset", operator) if operator

      Primitive.zr_struct_constructors(klass)
      klass.define_singleton_method(:members) { Primitive.zr_struct_members(self).dup }
      klass.define_singleton_method(:keyword_init?) { Primitive.zr_struct_keyword_init(self) }
      # rb_struct_s_inspect: the singleton class of an instance has it too.
      klass.define_singleton_method(:inspect) do
        path = Primitive.zr_real_class_path(self).dup
        Primitive.zr_struct_keyword_init(self) ? path << "(keyword_init: true)" : path
      end
      # The accessors are entries of the kernel's (lib/zr/runtime/kernel/struct.rb).
      Primitive.zr_struct_readers(klass, members)
      Primitive.zr_struct_writers(klass, members)
      # struct_register_under: the constant goes under the receiver, a
      # subclass of Struct too, and replaces one already there with a
      # warning. The class is whole by then, also for `inherited`.
      unless name.nil?
        name = class_name(name)
        if const_defined?(name, false)
          # rb_warn: with the caller's position, unless $VERBOSE is nil.
          Warning.warn("#{Primitive.zr_warn_position}warning: redefining constant #{self}::#{name}\n") unless $VERBOSE.nil?
          send(:remove_const, name)
        end
        const_set(name, klass)
      end
      Primitive.zr_class_inherited_m(self, klass)
      Primitive.zr_mod_eval_block(klass, body) if body
      klass
    end

    # A member that inspects as a bare name, a local or a constant name:
    # letters (any character past ASCII is one), digits and underscores,
    # not starting with a digit.
    def plain_member?(name)
      Primitive.attr! :hidden
      text = name.is_a?(Symbol) ? name.own_text : name.to_s
      return false if text.empty? || text.getbyte(0) >= 48 && text.getbyte(0) <= 57

      text.each_byte.all? { |b| (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || b == 95 || b >= 128 }
    end

    private :plain_member?

    private

    # The first argument when it is not a member nor nil: a String that
    # is the name of a constant under Struct.
    def class_name(arg)
      Primitive.attr! :hidden
      arg = Primitive.zr_str_operand(arg)
      raise NameError.new("identifier #{arg} needs to be constant", arg, receiver: self) unless Module.send(:const_name?, arg)

      arg
    end

    # rb_is_attrset_sym: a setter's name (`x=`) is no member.
    def member_name(m)
      Primitive.attr! :hidden
      m = Symbol.named(m)
      text = m.name
      raise ArgumentError, "invalid struct member: #{m}" if text.end_with?("=") && plain_member?(text.delete_suffix("="))

      m
    end
  end

  # These are entries of the kernel's (lib/zr/runtime/kernel/struct.rb):
  # `initialize`, `initialize_copy`, `==`, `eql?`, `hash`, `size`, `[]`,
  # `[]=` and `to_a`. Each does the usual calls itself, and sends the others
  # to a method here.
  Primitive.zr_struct_builtins(self)

  # `initialize` for all but values by position and keywords that name
  # members (zr_struct_initialize).
  #
  # Sizes come from the kernel: a program that patches Array#size or
  # Hash#empty? cannot reach inside the constructor, as it cannot in
  # CRuby's C.
  def initialize_members(*args, **keywords)
    Primitive.attr! :hidden
    Primitive.zr_frozen_error(self) if Primitive.zr_frozen_p_m(self)
    count = Primitive.zr_struct_size_m(self)
    keyword_init = Primitive.zr_struct_keyword_init(Primitive.zr_real_class(self))
    given = Primitive.zr_ary_len_m(args)
    # Keywords are a value by position when keyword_init says so, and
    # when it says nothing but values came by position too.
    if (keyword_init == false || (keyword_init.nil? && given > 0)) && Primitive.zr_hash_len_m(keywords) > 0
      args << keywords
      keywords = {}
      given += 1
    end
    # rb_struct_initialize_m: with keyword_init, one positional Hash is
    # the keywords.
    if keyword_init && given == 1 && Primitive.zr_hash_len_m(keywords) == 0 && args[0].is_a?(Hash)
      keywords = args.pop
      given = 0
    end
    if keyword_init || (given == 0 && Primitive.zr_hash_len_m(keywords) > 0)
      raise ArgumentError, wrong_arity(given + (keywords.empty? ? 0 : 1), 0) unless given == 0

      Primitive.zr_struct_clear(self)
      # Each key names its member as rb_struct_pos reads it, in the
      # order of the Hash.
      unknown = []
      keywords.each do |k, v|
        i = struct_pos(k)
        # An index key is named as the Integer it converts to.
        i ? Primitive.zr_struct_put_m(self, i, v) : unknown << (k.is_a?(Symbol) || k.is_a?(String) ? k : Primitive.zr_index_operand_m(k))
      end
      raise ArgumentError, "unknown keywords: #{unknown.join(', ')}" unless unknown.empty?
    else
      raise ArgumentError, +"struct size differs" if given > count

      Primitive.zr_struct_clear(self)
      i = 0
      while i < given
        Primitive.zr_struct_put_m(self, i, Primitive.zr_ary_at_m(args, i))
        i += 1
      end
    end
  end

  private :initialize_members

  # rb_struct_pos: a Symbol or a String names a member; any other key is
  # an index by to_int, from the end when negative. nil when it names
  # no member.
  def struct_pos(key)
    Primitive.attr! :hidden
    members = member_names
    return members.index(key.to_sym) if key.is_a?(Symbol) || key.is_a?(String)

    i = Primitive.zr_index_operand_m(key)
    i += Primitive.zr_ary_len_m(members) if i < 0
    i if i >= 0 && i < Primitive.zr_ary_len_m(members)
  end
  private :struct_pos

  # `initialize_copy` for a frozen struct, or from an object of another
  # class (zr_struct_initialize_copy).
  def initialize_copy_members(other)
    Primitive.attr! :hidden
    Kernel.instance_method(:initialize_copy).bind_call(self, other)
    Primitive.zr_struct_take(self, other)
  end
  private :initialize_copy_members

  # A member may be named `class`, so the class comes from the kernel.
  def members = member_names.dup

  # The names as the class stores them, which rb_struct_members reads: a
  # subclass's own `members`, instance or class, is not called.
  def member_names
    Primitive.attr! :hidden
    Primitive.zr_struct_members(Primitive.zr_real_class(self))
  end
  private :member_names

  # `[]` for a key that is not a Symbol or an Integer, or that names no
  # member (zr_struct_aref).
  def member_at(key)
    Primitive.attr! :hidden
    Primitive.zr_struct_get_m(self, member_index(key))
  end
  private :member_at

  # The same for `[]=` (zr_struct_aset).
  def member_at_set(key, value)
    Primitive.attr! :hidden
    i = member_index(key)
    Primitive.zr_frozen_error(self) if Primitive.zr_frozen_p_m(self)
    Primitive.zr_struct_put_m(self, i, value)
  end
  private :member_at_set

  # Each walk over the members reads the next one from the struct, as the C
  # does, so it sees what its block changed.
  def each
    return to_enum(:each) { size } unless block_given?

    i = 0
    while i < Primitive.zr_struct_size_m(self)
      yield Primitive.zr_struct_get_m(self, i)
      i += 1
    end
    self
  end

  def each_pair
    return to_enum(:each_pair) { size } unless block_given?

    names = member_names
    i = 0
    while i < Primitive.zr_struct_size_m(self)
      yield [Primitive.zr_ary_at_m(names, i), Primitive.zr_struct_get_m(self, i)]
      i += 1
    end
    self
  end

  def to_h
    return Primitive.zr_struct_to_h_m(self) unless block_given?

    names = member_names
    out = Primitive.zr_hash_new_for_m(Hash, Primitive.zr_struct_size_m(self))
    i = 0
    while i < Primitive.zr_struct_size_m(self)
      # rb_hash_set_pair names a bad pair without its index.
      pair = yield(Primitive.zr_ary_at_m(names, i), Primitive.zr_struct_get_m(self, i))
      a = Array.try_convert(pair) or raise TypeError, "wrong element type #{conversion_name(pair)} (expected array)"
      raise ArgumentError, "element has wrong array length (expected 2, was #{a.size})" unless a.size == 2

      out[a[0]] = a[1]
      i += 1
    end
    out
  end

  def deconstruct_keys(keys)
    return Primitive.zr_struct_to_h_m(self) if keys.nil?
    raise TypeError, "wrong argument type #{keys.class} (expected Array or nil)" unless keys.is_a?(Array)
    return {} if keys.size > Primitive.zr_struct_size_m(self)

    out = Primitive.zr_hash_new_for_m(Hash, keys.size)
    i = Primitive.zr_struct_part_m(self, keys, out)
    while i < keys.size
      key = keys[i]
      at = struct_pos(key) or break

      out[key] = Primitive.zr_struct_get_m(self, at)
      i += 1
    end
    out
  end

  # rb_get_values_at with struct_entry: a Range reads as Array's does, and
  # an index outside the members raises.
  def values_at(*indexes)
    size = Primitive.zr_struct_size_m(self)
    out = []
    indexes.each do |i|
      next if !Primitive.zr_fixnum_p_m(i) && Primitive.zr_ary_put_range_m(out, Primitive.zr_struct_values(self), i)

      n = Primitive.zr_index_operand_m(i)
      raise IndexError, "offset #{n} too small for struct(size:#{size})" if n < -size
      raise IndexError, "offset #{n} too large for struct(size:#{size})" if n >= size

      out << Primitive.zr_struct_get_m(self, n < 0 ? n + size : n)
    end
    out
  end

  def dig(key, *rest)
    # A member this struct does not hold is a miss, not an error, which
    # is what makes `dig` safe to chain.
    v = if (i = struct_pos(key)) then Primitive.zr_struct_get_m(self, i)
        end
    return v if rest.empty? || v.nil?

    Primitive.zr_dig_into(v, rest)
  end

  def select(*args)
    raise ArgumentError, wrong_arity(args.size, 0) unless args.empty?
    return to_enum(:select) { size } unless block_given?

    out = []
    i = 0
    while i < Primitive.zr_struct_size_m(self)
      out << Primitive.zr_struct_get_m(self, i) if yield(Primitive.zr_struct_get_m(self, i))
      i += 1
    end
    out
  end
  alias filter select

  # `hash` for a struct or a Data value with a member that hashes with a
  # call (zr_struct_hash): the class's hash, then each value's. `seed` is
  # the class's.
  def self.hash_members(struct, seed)
    Primitive.attr! :hidden
    # A struct met inside itself hashes as its class alone.
    Kernel.send(:outer_hash, struct, seed) do
      h = seed
      i = 0
      while i < Primitive.zr_struct_size_m(struct)
        h = Primitive.zr_hash_join_m(h, Kernel.send(:element_hash, Primitive.zr_struct_get_m(struct, i)))
        i += 1
      end
      h
    end
  end
  private_class_method :hash_members

  # The members of a struct or a Data value as inspect_struct writes them:
  # ` a=1, b=2`, or nothing for none.
  def self.inspect_members(struct, names)
    Primitive.attr! :hidden
    pairs = []
    names.each_index do |i|
      name = names[i]
      value = Primitive.zr_struct_get_m(struct, i)
      pairs << "#{plain_member?(name) ? name.own_text : name.inspect}=#{value.inspect}"
    end
    pairs.empty? ? "" : " #{pairs.join(', ')}"
  end
  private_class_method :inspect_members

  # The class shows by its path, as rb_struct_inspect writes it: always
  # in the marker of a struct reached again inside its own inspect, and
  # otherwise only when it is a name, not a #<Class:0x...>.
  def inspect
    path = Primitive.zr_class_path(Primitive.zr_real_class(self))
    return Primitive.zr_obj_form("#<struct #{path}:...>") if Primitive.zr_recursive_enter(self, :inspect)

    name = path unless path.start_with?("#")
    head = name ? "#<struct #{name}" : +"#<struct"

    begin
      Primitive.zr_obj_form("#{head}#{Struct.send(:inspect_members, self, member_names)}>")
    ensure
      Primitive.zr_recursive_leave(self, :inspect)
    end
  end
  alias to_s inspect

  private

  # The index a member name or position names, or the error CRuby
  # raises for one that is out of range.
  def member_index(key)
    Primitive.attr! :hidden
    members = member_names
    case key
    when Symbol, String
      i = members.index(key.to_sym)
      # invalid_struct_pos: rb_name_err_raise names the key as given and
      # the struct as the receiver, which did_you_mean reads.
      raise NameError.new("no member '#{key}' in struct", key, receiver: self) unless i

      i
    else
      i = Primitive.zr_index_operand_m(key)
      raise IndexError, "offset #{i} too small for struct(size:#{members.size})" if i < -members.size
      raise IndexError, "offset #{i} too large for struct(size:#{members.size})" if i >= members.size

      i % members.size
    end
  end
end
