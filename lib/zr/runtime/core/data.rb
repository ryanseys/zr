# frozen_string_literal: true

# Data: `Data.define` makes a class of immutable values, one per member,
# made with keywords or positionally. The names of the members are in a
# hidden variable of the class, and the values in the instance, as
# Struct's are (lib/zr/runtime/kernel/struct.rb).
class Data
  Primitive.zr_undef_alloc(self)

  class << self
    undef_method :new

    def define(*members, &body)
      members = members.map do |m|
        name = m.is_a?(String) ? m.to_sym : m
        raise TypeError, "#{m.inspect} is not a symbol nor a string" unless name.is_a?(Symbol)
        # rb_is_attrset_sym: a setter's name (`x=`), not an operator (`==`).
        raise ArgumentError, "invalid data member: #{name}" if name.end_with?("=") && Struct.send(:plain_member?, name.name.delete_suffix("="))

        name
      end
      dup = members.find { |m| members.count(m) > 1 }
      raise ArgumentError, "duplicate member: #{dup}" if dup

      klass = Primitive.zr_class_new_m(self)
      Primitive.zr_struct_define(klass, members.freeze)
      # setup_data: a defined class does not define again.
      klass.singleton_class.undef_method(:define)
      Primitive.zr_data_constructors(klass)
      klass.define_singleton_method(:members) { Primitive.zr_struct_members(self).dup }
      klass.define_singleton_method(:inspect) { to_s }
      Primitive.zr_struct_readers(klass, members)
      Primitive.zr_class_inherited_m(self, klass)
      Primitive.zr_mod_eval_block(klass, body) if body
      klass
    end
  end

  # `initialize` is an entry of the kernel's (lib/zr/runtime/kernel/data.rb,
  # zr_data_initialize). It sets the members in a call that names each one
  # time, and sends all other calls here. `==`, `eql?` and `hash` are the
  # kernel's too, the same functions as Struct's.
  Primitive.zr_data_builtins(self)

  # The members get their values, and then the object is frozen, before
  # anything raises (rb_data_initialize_m). `missing` and `unknown` are
  # built only when the call was wrong and the message needs them.
  def initialize_members(**kwargs)
    Primitive.attr! :hidden
    Primitive.zr_frozen_error(self) if Primitive.zr_frozen_p_m(self)
    members = member_names
    count = Primitive.zr_ary_len_m(members)
    seen = Array.new(count, false)
    named = 0
    unknown = nil
    Primitive.zr_struct_clear(self)
    # rb_data_initialize_m: a String key names a member as its Symbol
    # does, and so does a key that converts with to_str; any other key is
    # a TypeError. Missing members raise before unknown keys.
    kwargs.each do |key, value|
      name = case key
             when Symbol then key
             when String then key.to_sym
             else (key = String.try_convert(key) || raise(TypeError, "#{key.inspect} is not a symbol nor a string")).to_sym
             end
      i = members.index(name)
      if i
        named += 1 unless seen[i]
        Primitive.zr_struct_put_m(self, i, value)
        seen[i] = true
      else
        (unknown ||= []) << key
      end
    end
    freeze
    if named < count
      missing = []
      members.each_with_index { |name, i| missing << name unless seen[i] }
      raise ArgumentError, "missing keyword#{Primitive.zr_ary_len_m(missing) > 1 ? 's' : ''}: #{missing.map(&:inspect).join(', ')}"
    end
    return unless unknown

    raise ArgumentError, "unknown keyword#{Primitive.zr_ary_len_m(unknown) > 1 ? 's' : ''}: #{unknown.map(&:inspect).join(', ')}"
  end

  private :initialize_members

  # A copy stays frozen, whatever `clone` was told.
  def initialize_copy(other)
    super
    Primitive.zr_struct_take(self, other)
    freeze
  end

  # A member may be named `class`, so the class comes from the kernel.
  def members = member_names.dup

  # The names as the class stores them, which rb_data_members reads: a
  # subclass's own `members`, instance or class, is not called.
  def member_names
    Primitive.attr! :hidden
    Primitive.zr_struct_members(Primitive.zr_real_class(self))
  end
  private :member_names

  def to_h
    names = member_names
    out = {}
    names.each_index do |i|
      name = names[i]
      value = Primitive.zr_struct_get_m(self, i)
      unless block_given?
        out[name] = value
        next
      end
      # rb_hash_set_pair names a bad pair without its index.
      pair = yield(name, value)
      a = Array.try_convert(pair) or raise TypeError, "wrong element type #{conversion_name(pair)} (expected array)"
      raise ArgumentError, "element has wrong array length (expected 2, was #{a.size})" unless a.size == 2

      out[a[0]] = a[1]
    end
    out
  end

  def deconstruct_keys(keys)
    return to_h if keys.nil?
    raise TypeError, "wrong argument type #{keys.class} (expected Array or nil)" unless keys.is_a?(Array)
    names = member_names
    return {} if keys.size > names.size

    out = {}
    keys.each do |k|
      # A key that converts with to_str is its String (rb_data_deconstruct_keys).
      k = String.try_convert(k) || raise(TypeError, "#{k.inspect} is not a symbol nor a string") unless k.is_a?(Symbol) || k.is_a?(String)

      i = names.index(k.to_sym)
      break unless i

      out[k] = Primitive.zr_struct_get_m(self, i)
    end
    out
  end

  def deconstruct = Primitive.zr_struct_values(self)

  def with(**kwargs)
    return self if kwargs.empty?

    # rb_data_with: a new object of the class gets `initialize`, and the
    # class's own `new` is not called.
    copy = Primitive.zr_class_allocate(Primitive.zr_real_class(self))
    copy.send(:initialize, **to_h.merge(kwargs))
    copy
  end

  def inspect
    # rb_data_inspect: the class path, unless it is a temporary one;
    # the class's own `name` is not called.
    path = Primitive.zr_class_path(Primitive.zr_real_class(self))
    name = path unless path.start_with?("#")
    head = name ? "#<data #{name}" : +"#<data"
    # The marker of a recursion always names the class, as Struct's does.
    return Primitive.zr_obj_form("#<data #{path}:...>") if Primitive.zr_recursive_enter(self, :inspect)

    begin
      Primitive.zr_obj_form("#{head}#{Struct.send(:inspect_members, self, member_names)}>")
    ensure
      Primitive.zr_recursive_leave(self, :inspect)
    end
  end
  alias to_s inspect
end
