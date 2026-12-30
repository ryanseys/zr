# frozen_string_literal: true

# Derived from the C of CRuby and of its gems (Ruby or BSD-2-Clause); see
# THIRD_PARTY_NOTICES.md.
#
# Hash over the kernel's table: each, [], []=, fetch, delete, keys and
# values come from the kernel; the rest is written over them. A walk of
# a Hash's own table is Primitive.zr_hash_foreach, which a subclass's
# `each` leaves alone, as rb_hash_foreach does, and a read or a write of
# a pair inside another method is a primitive, never `self[key]`: a
# subclass sees only the calls hash.c makes by dispatch.
class Hash
  # hash.rb's: a default value or a default proc, and room for
  # `capacity` pairs. The block is read from the frame, so it is no
  # parameter, as in ruby's own.
  def initialize(ifnone = (ifnone_unset = true), capacity: 0)
    Primitive.attr! :ruby
    Primitive.zr_hash_init(self, capacity, ifnone_unset ? true : false, ifnone)
  end

  include Enumerable

  # The flag a `ruby2_keywords` method sets on the Hash it took from
  # keywords, so a later splat passes it on as keywords again.
  def self.ruby2_keywords_hash(hash)
    raise TypeError, no_implicit_conversion(hash, "Hash") unless hash.is_a?(Hash)

    # rb_hash_dup: the class, ivars, default and compare_by_identity stay.
    Primitive.zr_ruby2_hash_mark(Kernel.instance_method(:dup).bind_call(hash))
  end

  def self.ruby2_keywords_hash?(hash)
    raise TypeError, no_implicit_conversion(hash, "Hash") unless hash.is_a?(Hash)

    Primitive.zr_ruby2_hash_p(hash)
  end

  # Always a new Hash of the receiver's class, as rb_hash_s_create
  # builds it: a Hash given alone lends its pairs, but neither its
  # default nor its compare_by_identity.
  def self.[](*args)
    if args.size == 1 && (given = Hash.try_convert(args[0]))
      return Primitive.zr_hash_made_from_m(self, given) unless given.compare_by_identity?

      out = Primitive.zr_hash_new_for_m(self, given.size)
      Primitive.zr_hash_foreach(given) { |k, v| Primitive.zr_hash_aset_m(out, k, v) }
      return out
    end
    # rb_hash_s_create: one argument that converts with to_ary is the
    # pairs, each converted the same way. The kernel takes the plain ones.
    if args.size == 1 && (list = Array.try_convert(args[0]))
      out = Primitive.zr_hash_new_for_m(self, list.size)
      Primitive.zr_hash_set_pairs_m(out, list).upto(list.size - 1) do |i|
        item = list[i]
        pair = Array.try_convert(item)
        raise ArgumentError, "wrong element type #{item.nil? || item == true || item == false ? item.inspect : item.class} at #{i} (expected array)" unless pair
        raise ArgumentError, "invalid number of elements (#{pair.size} for 1..2)" unless pair.size.between?(1, 2)

        Primitive.zr_hash_aset_m(out, pair[0], pair[1])
      end
      return out
    end
    raise ArgumentError, +"odd number of arguments for Hash" if args.size.odd?

    out = Primitive.zr_hash_new_for_m(self, args.size / 2)
    i = 0
    while i < args.size
      Primitive.zr_hash_aset_m(out, args[i], args[i + 1])
      i += 2
    end
    out
  end

  def each_key
    return to_enum(:each_key) { size } unless block_given?

    Primitive.zr_hash_each_key_m(self)
  end

  def each_value
    return to_enum(:each_value) { size } unless block_given?

    Primitive.zr_hash_each_value_m(self)
  end

  def select
    return to_enum(__callee__) { size } unless block_given?

    # rb_hash_select walks a copy and deletes from it, so the block can
    # change the receiver.
    Primitive.zr_hash_keep_if_m(Primitive.zr_hash_table_copy_m(self))
  end
  alias filter select

  def reject
    return to_enum(:reject) { size } unless block_given?

    Primitive.zr_hash_delete_if_m(Primitive.zr_hash_table_copy_m(self))
  end

  def select!
    return to_enum(__callee__) { size } unless block_given?

    before = Primitive.zr_hash_len_m(self)
    Primitive.zr_frozen_error(self) if frozen?
    Primitive.zr_hash_keep_if_m(self)
    Primitive.zr_hash_len_m(self) == before ? nil : self
  end
  alias filter! select!

  def keep_if
    return to_enum(:keep_if) { size } unless block_given?

    Primitive.zr_frozen_error(self) if frozen?
    Primitive.zr_hash_keep_if_m(self)
  end

  def reject!
    return to_enum(:reject!) { size } unless block_given?

    before = Primitive.zr_hash_len_m(self)
    Primitive.zr_frozen_error(self) if frozen?
    Primitive.zr_hash_delete_if_m(self)
    Primitive.zr_hash_len_m(self) == before ? nil : self
  end

  def delete_if
    return to_enum(:delete_if) { size } unless block_given?

    Primitive.zr_frozen_error(self) if frozen?
    Primitive.zr_hash_delete_if_m(self)
  end

  # A subclass returns a plain Hash with the same pairs, default and
  # compare_by_identity, as rb_hash_to_h copies them.
  def to_h
    return Primitive.zr_hash_to_h_m(self) if block_given?

    instance_of?(Hash) ? self : Primitive.zr_hash_plain_m(self)
  end

  def to_hash = self

  # rb_hash_merge: a copy of the receiver as rb_hash_dup makes one, with
  # no `initialize_copy`, updated as merge! updates.
  def merge(*others, &block)
    out = Primitive.zr_hash_dup_m(self)
    i = 0
    while i < others.size
      out.update_from(others[i], &block)
      i += 1
    end
    out
  end

  # rb_hash_update walks its arguments in C: no frame of Array#each.
  def merge!(*others, &block)
    Primitive.zr_frozen_error(self) if frozen?
    i = 0
    while i < others.size
      update_from(others[i], &block)
      i += 1
    end
    self
  end
  alias update merge!

  # One argument of merge!: its pairs in, a block deciding a key both
  # have.
  def update_from(other)
    Primitive.attr! :hidden
    hash = Primitive.zr_convert_type(other, Hash, :to_hash)
    block_given? ? Primitive.zr_hash_merge_block_m(self, hash) : Primitive.zr_hash_merge_m(self, hash)
  end

  def store(key, value) = Primitive.zr_hash_aset_m(self, key, value)

  def key(value) = Primitive.zr_hash_key_m(self, value)
  def value?(value) = Primitive.zr_hash_value_p_m(self, value)
  alias has_value? value?

  def invert = Primitive.zr_hash_invert_m(self)

  def transform_values
    return to_enum(:transform_values) { size } unless block_given?

    Primitive.zr_hash_transform_values_m(Primitive.zr_hash_table_copy_m(self))
  end

  def transform_values!
    return to_enum(:transform_values!) { size } unless block_given?

    Primitive.zr_frozen_error(self) if frozen?
    Primitive.zr_hash_transform_values_m(self)
  end

  # A mapping that is given must be a Hash, nil too.
  def transform_keys(mapping = (none = true; nil))
    return to_enum(:transform_keys) { size } if none && !block_given?

    mapping = Primitive.zr_convert_type(mapping, Hash, :to_hash) unless none
    Primitive.zr_hash_transform_keys_m(self, mapping)
  end

  # A given mapping, nil too, converts before the frozen check.
  def transform_keys!(mapping = (none = true; nil))
    return to_enum(:transform_keys!) { size } if none && !block_given?

    mapping = Primitive.zr_convert_type(mapping, Hash, :to_hash) unless none
    Primitive.zr_frozen_error(self) if frozen?
    Primitive.zr_hash_transform_keys_bang_m(self, mapping)
  end

  # rb_hash_replace: the other's pairs, default and compare_by_identity,
  # in CRuby's order of refusals; a Hash replaced by itself stays.
  def replace(other)
    Primitive.zr_frozen_error(self) if frozen?
    hash = Primitive.zr_convert_type(other, Hash, :to_hash)
    Primitive.zr_frozen_error(self) if frozen?
    return self if equal?(hash)
    raise RuntimeError, +"can't replace hash during iteration" if Primitive.zr_hash_iterating_p(self)

    Primitive.zr_hash_replace_m(self, hash)
  end

  def clear = Primitive.zr_hash_clear(self)

  def default=(value)
    Primitive.zr_hash_set_default(self, value)
  end

  def default_proc = Primitive.zr_hash_default_proc(self)

  def default_proc=(pr)
    Primitive.zr_frozen_error(self) if frozen?
    unless pr.nil? || pr.is_a?(Proc)
      made = Primitive.zr_check_call(pr, :to_proc)
      raise TypeError, "wrong default_proc type #{Primitive.zr_class_name_of(pr)} (expected Proc)" if made.nil?
      raise TypeError, cant_convert_gives(pr, "Proc", :to_proc, made) unless made.is_a?(Proc)

      pr = made
    end
    Primitive.zr_hash_set_default_proc(self, pr)
  end

  # rb_hash_any_p: each pair, as one value that a two-parameter block
  # splits, against the pattern or the block. The walk is the Hash's
  # own, not a send of `each`.
  def any?(pattern = (bare = true; nil))
    return false if Primitive.zr_hash_len_m(self) == 0
    return block_given? ? Primitive.zr_hash_any_m(self) : true if bare

    Primitive.zr_warn_here_m("given block not used") if block_given?
    Primitive.zr_hash_foreach(self) { |k, v| return true if pattern === [k, v] }
    false
  end

  # `default` with no argument returns the default value; with a key, the
  # value that a default proc would return for it.
  def default(key = (none = true; nil))
    return Primitive.zr_hash_default_value(self) if none

    proc = Primitive.zr_hash_default_proc(self)
    proc ? proc.call(self, key) : Primitive.zr_hash_default_value(self)
  end

  # `delete(key) { |key| }`: the block's return value for a missing key.
  def delete(key) = Primitive.zr_hash_delete1(self, key)

  # The whole Hash copied, as rb_hash_compact copies it, less the nils.
  def compact
    Primitive.zr_hash_compact_m(Primitive.zr_hash_dup_m(self))
  end

  def compact!
    Primitive.zr_frozen_error(self) if frozen?
    before = Primitive.zr_hash_len_m(self)
    Primitive.zr_hash_compact_m(self)
    Primitive.zr_hash_len_m(self) == before ? nil : self
  end

  def flatten(depth = 1)
    depth = Integer.send(:int_operand, depth)
    return to_a if depth.zero?

    out = Primitive.zr_hash_flat_m(self)
    return out if depth == 1

    # A negative depth flattens all the way down, as Array#flatten has it.
    depth.negative? ? out.flatten : out.flatten(depth - 1)
  end

  def rehash = Primitive.zr_hash_rehash(self)

  def assoc(key) = Primitive.zr_hash_assoc_m(self, key)
  def rassoc(value) = Primitive.zr_hash_rassoc_m(self, value)

  def shift
    Primitive.zr_frozen_error(self) if frozen?
    Primitive.zr_hash_shift(self)
  end

  # The order of the pairs does not matter. A Hash that contains itself uses
  # a fixed value for the reference back, so the walk ends. Pairs that hash
  # with no call need no recursion guard (`zr_hash_leaf_hash`, which adds
  # them as this does).
  def hash
    leaf = Primitive.zr_hash_leaf_hash(self)
    return leaf if leaf

    Kernel.send(:outer_hash, self, (Primitive.zr_hash_len_m(self) * 31) + 2) do
      total = Primitive.zr_hash_hash_start_m(self)
      Primitive.zr_hash_foreach(self) do |k, v|
        total = Primitive.zr_hash_add_pair_m(total, Kernel.send(:element_hash, k), Kernel.send(:element_hash, v))
      end
      total
    end
  end

  # Each comparison reads the other side as a Hash, and gives the class
  # that it got when the argument is not one.
  def <=(other) = Primitive.zr_hash_within_m(self, hash_operand(other))

  def <(other)
    other = hash_operand(other)
    Primitive.zr_hash_len_m(self) < Primitive.zr_hash_len_m(other) && Primitive.zr_hash_within_m(self, other)
  end

  def >=(other) = Primitive.zr_hash_within_m(hash_operand(other), self)

  def >(other)
    other = hash_operand(other)
    Primitive.zr_hash_len_m(other) < Primitive.zr_hash_len_m(self) && Primitive.zr_hash_within_m(other, self)
  end

  # rb_to_hash_type: to_hash must give a Hash, nil too.
  def hash_operand(other)
    Primitive.attr! :hidden
    Primitive.zr_convert_type(other, Hash, :to_hash)
  end

  def to_proc
    h = self
    Primitive.zr_proc_anonymous1(lambda { |k| Primitive.zr_hash_aref_m(h, k) })
  end

  def deconstruct_keys(keys) = self

  def self.try_convert(object)
    return object if Hash === object

    converted = Primitive.zr_check_call(object, :to_hash)
    raise TypeError, cant_convert_gives(object, "Hash", :to_hash, converted) unless converted.nil? || Hash === converted

    converted
  end

  def compare_by_identity = Primitive.zr_hash_compare_by_identity(self)

  def compare_by_identity? = Primitive.zr_hash_identity_p(self)

end
