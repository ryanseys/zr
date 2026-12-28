# frozen_string_literal: true

# Struct: `Struct.new` makes a class whose instances hold one value
# per member. The members sit in a hidden instance variable of the
# class and the values in one of the instance, as CRuby keeps them, so
# neither shows in `instance_variables`.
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
      Primitive.zr_define_alloc(klass)
      # The members come first, where the kernel looks first
      # (zr_struct_row).
      Primitive.zr_hidden_set(klass, :__members__, members.freeze)
      Primitive.zr_hidden_set(klass, :__keyword_init__, keyword_init)
      # setup_struct: each member's setter is its name with `=`, which an
      # operator other than [] cannot take (rb_id_attrset).
      operator = members.find { |m| Primitive.zr_table_member_p(OPERATORS, m) }
      raise NameError.new("cannot make operator ID #{operator.inspect} attrset", operator) if operator

      klass.define_singleton_method(:new, Class.instance_method(:new))
      klass.define_singleton_method(:[], Class.instance_method(:new))
      klass.define_singleton_method(:members) { Primitive.zr_struct_members(self).dup }
      klass.define_singleton_method(:keyword_init?) { Primitive.zr_struct_keyword_init(self) }
      klass.define_singleton_method(:inspect) { keyword_init? ? "#{self}(keyword_init: true)" : to_s }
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
      text = name.is_a?(Symbol) ? name.own_text : name.to_s
      return false if text.empty? || text.getbyte(0) >= 48 && text.getbyte(0) <= 57

      text.each_byte.all? { |b| (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || b == 95 || b >= 128 }
    end

    private :plain_member?

    private

    # The first argument when it is not a member nor nil: a String that
    # is the name of a constant under Struct.
    def class_name(arg)
      arg = Primitive.zr_str_operand(arg)
      raise NameError, "identifier #{arg} needs to be constant" unless arg.getbyte(0).between?(65, 90)

      arg
    end

    # rb_to_symbol: a Symbol, a String, or the String that to_str gives.
    # rb_is_attrset_sym: a setter's name (`x=`) is no member.
    def member_name(m)
      unless m.is_a?(Symbol)
        text = String.try_convert(m) or raise TypeError, "#{m.inspect} is not a symbol nor a string"
        m = text.to_sym
      end
      text = m.name
      raise ArgumentError, "invalid struct member: #{m}" if text.end_with?("=") && plain_member?(text.delete_suffix("="))

      m
    end
  end

  # The values come from the kernel (zr_struct_values), which makes them
  # for an allocated struct at the first read, so a member returns nil
  # before any initialize runs.
  #
  # `initialize` is an entry of the kernel's (lib/zr/runtime/kernel/struct.rb,
  # zr_struct_initialize). It makes the values of a call by position
  # itself, and sends all other calls here.
  Primitive.zr_struct_builtins(self)

  # Sizes come from the kernel: a program that patches Array#size or
  # Hash#empty? cannot reach inside the constructor, as it cannot in
  # CRuby's C. `members`, and not the class's, which returns a copy:
  # nothing here changes the entry, and rb_struct_initialize also reads
  # the class's own. The values bind by index rather than by each_with_index, which
  # would cost an Array and a Proc per call.
  def initialize_members(*args, **keywords)
    Primitive.attr! :hidden
    members = member_names
    count = Primitive.zr_ary_len_m(members)
    values = Array.new(count)
    Primitive.zr_hidden_set(self, :__values__, values)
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

      # Each key names its member as rb_struct_pos reads it, in the
      # order of the Hash.
      unknown = []
      keywords.each do |k, v|
        i = struct_pos(k)
        # An index key is named as the Integer it converts to.
        i ? values[i] = v : unknown << (k.is_a?(Symbol) || k.is_a?(String) ? k : Primitive.zr_index_operand_m(k))
      end
      raise ArgumentError, "unknown keywords: #{unknown.join(', ')}" unless unknown.empty?
    else
      raise ArgumentError, +"struct size differs" if given > count

      i = 0
      while i < given
        values[i] = Primitive.zr_ary_at_m(args, i)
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

  # rb_hash_set_pair: each pair that a to_h block makes.
  def to_h_pairs(pairs)
    Primitive.attr! :hidden
    out = {}
    pairs.each do |k, v|
      pair = yield(k, v)
      a = Array.try_convert(pair) or raise TypeError, "wrong element type #{conversion_name(pair)} (expected array)"
      raise ArgumentError, "element has wrong array length (expected 2, was #{a.size})" unless a.size == 2

      out[a[0]] = a[1]
    end
    out
  end
  private :to_h_pairs

  # `initialize_copy` is an entry of the kernel's too
  # (zr_struct_initialize_copy), which sends all but a copy from a struct
  # of the same class here.
  def initialize_copy_members(other)
    Primitive.attr! :hidden
    Kernel.instance_method(:initialize_copy).bind_call(self, other)
    Primitive.zr_hidden_set(self, :__values__, Primitive.zr_struct_values(other).dup)
    self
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

  # `to_a`, `deconstruct` and `values` are entries of the kernel's
  # (zr_struct_to_a).

  def size = Primitive.zr_ary_len_m(member_names)
  alias length size

  def [](key)
    Primitive.zr_struct_values(self)[member_index(key)]
  end

  def []=(key, value)
    Primitive.zr_frozen_error(self) if frozen?
    Primitive.zr_struct_values(self)[member_index(key)] = value
  end

  def each(&block)
    return to_enum(:each) { size } unless block

    Primitive.zr_struct_values(self).each(&block)
    self
  end

  def each_pair
    return to_enum(:each_pair) { size } unless block_given?

    values = Primitive.zr_struct_values(self)
    names = member_names
    names.each_index { |i| yield [names[i], values[i]] }
    self
  end

  def to_h(&block)
    pairs = member_names.zip(Primitive.zr_struct_values(self))
    block ? to_h_pairs(pairs, &block) : pairs.to_h
  end

  def deconstruct_keys(keys)
    return to_h if keys.nil?
    raise TypeError, "wrong argument type #{keys.class} (expected Array or nil)" unless keys.is_a?(Array)
    names = member_names
    return {} if keys.size > names.size

    values = Primitive.zr_struct_values(self)
    out = {}
    keys.each do |k|
      i = struct_pos(k)
      break unless i

      out[k] = values[i]
    end
    out
  end

  # rb_get_values_at with struct_entry: a Range reads as Array's does, and
  # an index outside the members raises.
  def values_at(*indexes)
    values = Primitive.zr_struct_values(self)
    size = Primitive.zr_ary_len_m(values)
    out = []
    indexes.each do |i|
      if i.is_a?(Range)
        out.concat(values.values_at(i))
        next
      end
      n = Primitive.zr_index_operand_m(i)
      raise IndexError, "offset #{n} too small for struct(size:#{size})" if n < -size
      raise IndexError, "offset #{n} too large for struct(size:#{size})" if n >= size

      out << values[n]
    end
    out
  end

  def dig(key, *rest)
    # A member this struct does not hold is a miss, not an error, which
    # is what makes `dig` safe to chain.
    v = if (i = struct_pos(key)) then Primitive.zr_struct_values(self)[i]
        end
    return v if rest.empty? || v.nil?

    Primitive.zr_dig_into(v, rest)
  end

  def select(*args, &block)
    raise ArgumentError, wrong_arity(args.size, 0) unless args.empty?
    return to_enum(:select) { size } unless block

    Primitive.zr_struct_values(self).select(&block)
  end
  alias filter select

  def ==(other)
    return true if equal?(other)
    return false unless Primitive.zr_real_class(other).equal?(Primitive.zr_real_class(self))

    # rb_exec_recursive_paired: the same pair met again is equal.
    return true if Primitive.zr_recursive_enter_paired(self, other, :==)

    begin
      Primitive.zr_struct_values(self) == Primitive.zr_struct_values(other)
    ensure
      Primitive.zr_recursive_leave(self, :==)
    end
  end

  def eql?(other)
    return true if equal?(other)
    return false unless Primitive.zr_real_class(other).equal?(Primitive.zr_real_class(self))

    # rb_exec_recursive_paired: the same pair met again is equal.
    return true if Primitive.zr_recursive_enter_paired(self, other, :eql?)

    # recursive_eql: rb_eql of each pair of values; one class has one
    # count of members.
    begin
      mine = Primitive.zr_struct_values(self)
      theirs = Primitive.zr_struct_values(other)
      i = 0
      while i < Primitive.zr_ary_len_m(mine)
        return false unless Primitive.zr_rb_eql(Primitive.zr_ary_aref1_m(mine, i), Primitive.zr_ary_aref1_m(theirs, i))

        i += 1
      end
      true
    ensure
      Primitive.zr_recursive_leave(self, :eql?)
    end
  end

  # The class's hash, then each value's, as Array#hash joins them, with
  # no Array of the two (rb_struct_hash). Values that hash with no call
  # need no recursion guard (`zr_ary_leaf_hash`).
  def hash
    mask = 72057594037927935
    values = Primitive.zr_struct_values(self)
    seed = Primitive.zr_rb_hash(Primitive.zr_real_class(self)) & mask
    leaf = Primitive.zr_ary_leaf_hash(values, seed)
    return leaf if leaf

    # A struct met inside itself hashes as its class alone.
    Kernel.send(:outer_hash, self, seed) do
      h = seed
      i = 0
      while i < Primitive.zr_ary_len_m(values)
        h = (h * 31 + (Kernel.send(:element_hash, Primitive.zr_ary_aref1_m(values, i)) & mask)) & mask
        i += 1
      end
      h
    end
  end

  # The class shows by its path, as rb_struct_inspect writes it: always
  # in the marker of a struct reached again inside its own inspect, and
  # otherwise only when it is a name, not a #<Class:0x...>.
  def inspect
    path = Primitive.zr_class_path(Primitive.zr_real_class(self))
    return Primitive.zr_obj_form("#<struct #{path}:...>") if Primitive.zr_recursive_enter(self, :inspect)

    name = path unless path.start_with?("#")
    head = name ? "#<struct #{name}" : +"#<struct"

    begin
      pairs = member_names.zip(Primitive.zr_struct_values(self)).map { |m, v| "#{Struct.send(:plain_member?, m) ? m.own_text : m.inspect}=#{v.inspect}" }
      Primitive.zr_obj_form(pairs.empty? ? "#{head}>" : "#{head} #{pairs.join(', ')}>")
    ensure
      Primitive.zr_recursive_leave(self, :inspect)
    end
  end
  alias to_s inspect

  private

  # The index a member name or position names, or the error CRuby
  # raises for one that is out of range.
  # The value at `index`, counted from the end when negative, or nil
  # where the struct is shorter.
  def at_or_nil(index)
    Primitive.attr! :hidden
    count = Primitive.zr_ary_len_m(member_names)
    index += count if index.negative?
    index.between?(0, count - 1) ? Primitive.zr_struct_values(self)[index] : nil
  end
  private :at_or_nil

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
