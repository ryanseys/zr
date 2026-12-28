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
      out = allocate
      Primitive.zr_hash_foreach(given) { |k, v| Primitive.zr_hash_aset_m(out, k, v) }
      return out
    end
    # rb_hash_s_create: one argument that converts with to_ary is the
    # pairs, each converted the same way.
    if args.size == 1 && (list = Array.try_convert(args[0]))
      out = allocate
      list.each_with_index do |item, i|
        pair = Array.try_convert(item)
        raise ArgumentError, "wrong element type #{item.nil? || item == true || item == false ? item.inspect : item.class} at #{i} (expected array)" unless pair
        raise ArgumentError, "invalid number of elements (#{pair.size} for 1..2)" unless pair.size.between?(1, 2)

        Primitive.zr_hash_aset_m(out, pair[0], pair[1])
      end
      return out
    end
    raise ArgumentError, +"odd number of arguments for Hash" if args.size.odd?

    out = allocate
    i = 0
    while i < args.size
      Primitive.zr_hash_aset_m(out, args[i], args[i + 1])
      i += 2
    end
    out
  end

  # An empty plain Hash with this one's compare_by_identity and nothing
  # else of it, as hash_dup_with_compare_by_id starts one.
  def identity_shaped
    Primitive.attr! :hidden
    out = {}
    Primitive.zr_hash_identity_p(self) ? out.compare_by_identity : out
  end

  # hash_dup_with_compare_by_id: a plain Hash with a copy of the table
  # and compare_by_identity, and no default. The keys are not hashed
  # again.
  def table_copy
    Primitive.attr! :hidden
    out = Primitive.zr_hash_copy_from({}, self)
    out.default = nil
    out
  end

  def each_key
    return to_enum(:each_key) { size } unless block_given?

    Primitive.zr_hash_foreach(self) { |k, _| yield(k) }
    self
  end

  def each_value
    return to_enum(:each_value) { size } unless block_given?

    Primitive.zr_hash_foreach(self) { |_, v| yield(v) }
    self
  end

  def select
    return to_enum(__callee__) { size } unless block_given?

    # rb_hash_select walks a copy and deletes from it, so the block can
    # change the receiver.
    out = table_copy
    Primitive.zr_hash_foreach(out) { |k, v| Primitive.zr_hash_delete_m(out, k) unless yield(k, v) }
    out
  end
  alias filter select

  def reject
    return to_enum(:reject) { size } unless block_given?

    out = table_copy
    Primitive.zr_hash_foreach(out) { |k, v| Primitive.zr_hash_delete_m(out, k) if yield(k, v) }
    out
  end

  def select!
    return to_enum(__callee__) { size } unless block_given?

    before = Primitive.zr_hash_len_m(self)
    Primitive.zr_frozen_error(self) if frozen?
    Primitive.zr_hash_foreach(self) { |k, v| Primitive.zr_hash_delete_m(self, k) unless yield(k, v) }
    Primitive.zr_hash_len_m(self) == before ? nil : self
  end
  alias filter! select!

  def keep_if
    return to_enum(:keep_if) { size } unless block_given?

    Primitive.zr_frozen_error(self) if frozen?
    Primitive.zr_hash_foreach(self) { |k, v| Primitive.zr_hash_delete_m(self, k) unless yield(k, v) }
    self
  end

  def reject!
    return to_enum(:reject!) { size } unless block_given?

    before = Primitive.zr_hash_len_m(self)
    Primitive.zr_frozen_error(self) if frozen?
    Primitive.zr_hash_foreach(self) { |k, v| Primitive.zr_hash_delete_m(self, k) if yield(k, v) }
    Primitive.zr_hash_len_m(self) == before ? nil : self
  end

  def delete_if
    return to_enum(:delete_if) { size } unless block_given?

    Primitive.zr_frozen_error(self) if frozen?
    Primitive.zr_hash_foreach(self) { |k, v| Primitive.zr_hash_delete_m(self, k) if yield(k, v) }
    self
  end

  # A subclass returns a plain Hash with the same pairs, default and
  # compare_by_identity, as rb_hash_to_h copies them.
  def to_h(&block)
    unless block
      return self if instance_of?(Hash)

      return Primitive.zr_hash_replace_m({}, self)
    end

    mapped_to_h(&block)
  end

  # rb_hash_to_h_block: a Hash of the pair that the block gives for each
  # pair. ENV#to_h shares it.
  def mapped_to_h
    Primitive.attr! :hidden
    out = {}
    Primitive.zr_hash_foreach(self) do |k, v|
      given = yield(k, v)
      # rb_check_array_type: a pair that converts with to_ary.
      pair = Array.try_convert(given)
      raise TypeError, "wrong element type #{given.class} (expected array)" unless pair
      raise ArgumentError, "element has wrong array length (expected 2, was #{pair.size})" unless pair.size == 2

      out[pair[0]] = pair[1]
    end
    out
  end

  def to_hash = self

  def to_a
    out = []
    Primitive.zr_hash_foreach(self) { |k, v| out << [k, v] }
    out
  end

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
    Primitive.zr_hash_foreach(hash) do |k, v|
      if block_given? && Primitive.zr_hash_key_p_m(self, k)
        # rb_hash_update_block_i: the block runs inside the update of the
        # receiver, which counts as an iteration of it.
        Primitive.zr_hash_iter_enter(self)
        begin
          v = yield(k, Primitive.zr_hash_fetch_m(self, k, nil), v)
        ensure
          Primitive.zr_hash_iter_leave(self)
        end
      end
      Primitive.zr_hash_aset_m(self, k, v)
    end
  end

  def store(key, value) = Primitive.zr_hash_aset_m(self, key, value)

  def key(value)
    Primitive.zr_hash_foreach(self) { |k, v| return k if Primitive.zr_rb_equal(v, value) }
    nil
  end

  def value?(value)
    Primitive.zr_hash_foreach(self) { |_, v| return true if Primitive.zr_rb_equal(v, value) }
    false
  end
  alias has_value? value?

  def invert
    out = {}
    Primitive.zr_hash_foreach(self) { |k, v| out[v] = k }
    out
  end

  def transform_values
    return to_enum(:transform_values) { size } unless block_given?

    out = identity_shaped
    Primitive.zr_hash_foreach(self) { |k, v| out[k] = yield(v) }
    out
  end

  def transform_values!
    return to_enum(:transform_values!) { size } unless block_given?

    Primitive.zr_frozen_error(self) if frozen?
    Primitive.zr_hash_foreach(self) do |k, v|
      v = yield(v)
      # The block may freeze the receiver; the store then raises.
      Primitive.zr_frozen_error(self) if frozen?
      Primitive.zr_hash_store(self, k, v)
    end
    self
  end

  # A mapping that is given must be a Hash, nil too.
  def transform_keys(mapping = (none = true; nil))
    return to_enum(:transform_keys) { size } if none && !block_given?

    mapping = Primitive.zr_convert_type(mapping, Hash, :to_hash) unless none
    out = {}
    Primitive.zr_hash_foreach(self) do |k, v|
      new_key = if mapping && Primitive.zr_hash_key_p_m(mapping, k) then Primitive.zr_hash_fetch_m(mapping, k, nil)
                elsif block_given? then yield(k)
                else k
                end
      out[new_key] = v
    end
    out
  end

  # rb_hash_transform_keys_bang: each pair taken out and put back under
  # its new key, in the order the pairs were, a key another pair has
  # already moved to left where it is. A given mapping, nil too,
  # converts before the frozen check.
  def transform_keys!(mapping = (none = true; nil))
    return to_enum(:transform_keys!) { size } if none && !block_given?

    mapping = Primitive.zr_convert_type(mapping, Hash, :to_hash) unless none
    Primitive.zr_frozen_error(self) if frozen?
    moved = {}
    pairs = []
    Primitive.zr_hash_foreach(self) { |k, v| pairs << [k, v] }
    pairs.each do |k, v|
      new_key = if mapping && Primitive.zr_hash_key_p_m(mapping, k) then Primitive.zr_hash_fetch_m(mapping, k, nil)
                elsif block_given? then yield(k)
                else k
                end
      Primitive.zr_hash_delete_m(self, k) unless Primitive.zr_hash_key_p_m(moved, k)
      Primitive.zr_hash_aset_m(self, new_key, v)
      Primitive.zr_hash_aset_m(moved, new_key, nil)
    end
    self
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
    pr = pr.to_proc if !pr.nil? && !pr.is_a?(Proc) && pr.respond_to?(:to_proc)
    unless pr.nil? || pr.is_a?(Proc)
      raise TypeError, "wrong default_proc type #{pr.class} (expected Proc)"
    end
    if pr&.lambda? && pr.arity != 2 && (pr.arity >= 0 || pr.arity < -3)
      raise TypeError, "default_proc takes two arguments (2 for #{pr.arity})"
    end

    Primitive.zr_hash_set_default_proc(self, pr)
  end

  def dig(key, *rest)
    v = Primitive.zr_hash_aref_m(self, key)
    rest.empty? || v.nil? ? v : Primitive.zr_dig_into(v, rest)
  end

  def fetch_values(*keys, &block)
    keys.map { |k| Primitive.zr_hash_fetch_m(self, k, block) }
  end

  def values_at(*keys)
    keys.map { |k| Primitive.zr_hash_aref_m(self, k) }
  end

  def slice(*keys)
    out = identity_shaped
    keys.each { |k| out[k] = Primitive.zr_hash_fetch_m(self, k, nil) if Primitive.zr_hash_key_p_m(self, k) }
    out
  end

  # A plain Hash: the default and default proc are not copied.
  def except(*keys)
    out = identity_shaped
    Primitive.zr_hash_foreach(self) { |k, v| out[k] = v }
    keys.each { |k| out.delete(k) }
    out
  end

  # rb_hash_any_p: each pair, as one value that a two-parameter block
  # splits, against the pattern or the block. The walk is the Hash's
  # own, not a send of `each`.
  def any?(pattern = (bare = true; nil), &block)
    return false if Primitive.zr_hash_len_m(self) == 0

    Primitive.zr_warn_here_m("given block not used") if block && !bare
    return true if bare && !block

    Primitive.zr_hash_foreach(self) do |k, v|
      pair = [k, v]
      return true if bare ? yield(pair) : pattern === pair
    end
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
  def delete(key)
    Primitive.zr_frozen_error(self) if frozen?
    return Primitive.zr_hash_delete_m(self, key) if Primitive.zr_hash_key_p_m(self, key) || !block_given?

    yield key
  end

  # The whole Hash copied, as rb_hash_compact copies it, less the nils.
  def compact
    out = Primitive.zr_hash_dup_m(self)
    Primitive.zr_hash_foreach(out) { |k, v| Primitive.zr_hash_delete_m(out, k) if v.nil? }
    out
  end

  def compact!
    Primitive.zr_frozen_error(self) if frozen?
    before = Primitive.zr_hash_len_m(self)
    Primitive.zr_hash_foreach(self) { |k, v| Primitive.zr_hash_delete_m(self, k) if v.nil? }
    Primitive.zr_hash_len_m(self) == before ? nil : self
  end

  def flatten(depth = 1)
    depth = Primitive.zr_index_operand_m(depth)
    return to_a if depth.zero?

    out = []
    Primitive.zr_hash_foreach(self) { |k, v| out << k << v }
    return out if depth == 1

    # A negative depth flattens all the way down, as Array#flatten has it.
    depth.negative? ? out.flatten : out.flatten(depth - 1)
  end

  def rehash = Primitive.zr_hash_rehash(self)

  def assoc(key)
    # assoc_i: rb_equal(key, k), so the key given is asked.
    Primitive.zr_hash_foreach(self) { |k, v| return [k, v] if Primitive.zr_rb_equal(key, k) }
    nil
  end

  def rassoc(value)
    Primitive.zr_hash_foreach(self) { |k, v| return [k, v] if Primitive.zr_rb_equal(v, value) }
    nil
  end

  def shift
    Primitive.zr_frozen_error(self) if frozen?
    Primitive.zr_hash_foreach(self) do |k, v|
      Primitive.zr_hash_delete_m(self, k)
      return [k, v]
    end
    nil
  end

  # The same two Hashes compared again inside their own comparison is a
  # recursion, which gives equal, as rb_exec_recursive_paired does.
  def eql?(other)
    return true if equal?(other)
    # hash_equal: an object that is not a Hash but responds to to_hash
    # answers by its own eql?.
    return Kernel === other && other.respond_to?(:to_hash) && !!other.eql?(self) unless Hash === other
    return false unless Primitive.zr_hash_len_m(self) == Primitive.zr_hash_len_m(other)
    return false unless Primitive.zr_hash_len_m(self).zero? || compare_by_identity? == other.compare_by_identity?
    return true if Primitive.zr_recursive_enter_paired(self, other, :eql?)

    begin
      Primitive.zr_hash_foreach(self) do |k, v|
        return false unless Primitive.zr_hash_key_p_m(other, k) && Primitive.zr_rb_eql(v, Primitive.zr_hash_fetch_m(other, k, nil))
      end
      true
    ensure
      Primitive.zr_recursive_leave(self, :eql?)
    end
  end

  # Order does not matter: the pairs' hashes combine by a sum.
  # A hash that contains itself uses a fixed value for the reference
  # back, so the walk ends.
  def hash
    Kernel.send(:outer_hash, self, (Primitive.zr_hash_len_m(self) * 31) + 2) do
      # rb_hash_start: an empty Hash does not hash to 0.
      total = Primitive.zr_hash_len_m(self) + 0x2545F4914F6CDD
      Primitive.zr_hash_foreach(self) { |k, v| total = (total + [k, v].hash) & 0x3FFFFFFFFFFFFFFF }
      total
    end
  end

  # Each comparison reads the other side as a Hash, and gives the class
  # that it got when the argument is not one.
  def <=(other) = within(hash_operand(other))

  def <(other)
    other = hash_operand(other)
    Primitive.zr_hash_len_m(self) < Primitive.zr_hash_len_m(other) && within(other)
  end

  def >=(other) = hash_operand(other).within(self)

  def >(other)
    other = hash_operand(other)
    Primitive.zr_hash_len_m(other) < Primitive.zr_hash_len_m(self) && other.within(self)
  end

  # hash_le: every pair of the receiver is a pair of `other`.
  def within(other)
    Primitive.attr! :hidden
    Primitive.zr_hash_foreach(self) do |k, v|
      return false unless Primitive.zr_hash_key_p_m(other, k) && Primitive.zr_rb_equal(Primitive.zr_hash_fetch_m(other, k, nil), v)
    end
    true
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
