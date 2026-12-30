# frozen_string_literal: true

# The small methods of the basic classes: each is one function of the
# kernel, which the compiler puts into the method when it is a short one.
# This file is the first, since the others call these methods while they
# load.
module Kernel
  def class = Primitive.zr_obj_class_m(self)
  def instance_variable_get(name) = Primitive.zr_obj_ivar_get_m(self, name)
end

class NilClass
  def to_s = Primitive.zr_nil_to_s
  def inspect = Primitive.zr_nil_inspect
end

class TrueClass
  def to_s = Primitive.zr_true_to_s
  alias inspect to_s
end

class FalseClass
  def to_s = Primitive.zr_false_to_s
  alias inspect to_s
end

class Integer
  def to_s(base = 10) = Primitive.zr_int_to_s(self, base)
  def to_f = Primitive.zr_int_float(self)
end

class Float
  def to_i = Primitive.zr_flo_to_i(self)
  def abs = Primitive.zr_flo_abs(self)
  alias magnitude abs
  def nan? = Primitive.zr_flo_nan_p(self)
  def infinite? = Primitive.zr_flo_infinite_p(self)
  def finite? = Primitive.zr_flo_finite_p(self)
  def hash = Primitive.zr_flo_hash(self)
  def eql?(other) = Primitive.zr_flo_eql_p(self, other)
end

class String
  def length = Primitive.zr_str_length_m(self)
  alias size length
  def empty? = Primitive.zr_str_empty_p_m(self)
  def to_s = Primitive.zr_str_to_s_m(self)
  alias to_str to_s
  def to_sym = Primitive.zr_str_to_sym(self)
  alias intern to_sym
  def dup = Primitive.zr_str_dup_m(self)
  def +@ = Primitive.zr_str_uplus(self)
  def -@ = Primitive.zr_str_uminus(self)
  def hash = Primitive.zr_str_hash_m(self)
  def <=>(other) = Primitive.zr_str_cmp(self, other)
  def +(other) = Primitive.zr_str_plus(self, other)
  def *(times) = Primitive.zr_str_times(self, times)
  def reverse = Primitive.zr_str_reverse(self)
end

class Symbol
  # Ruby keeps one frozen name String for each Symbol (rb_sym2str), so this
  # gives the same object each time.
  def to_s = Primitive.zr_sym_text(self)
  def length = Primitive.zr_str_length_m(Primitive.zr_sym_text(self))
  alias size length
  def empty? = Primitive.zr_str_empty_p_m(Primitive.zr_sym_text(self))
  def <=>(other) = Primitive.zr_sym_cmp(self, other)
end

class Hash
  def size = Primitive.zr_hash_len_m(self)
  alias length size
  def empty? = Primitive.zr_hash_empty_p_m(self)

  def key?(key) = Primitive.zr_hash_key_p_m(self, key)
  alias has_key? key?
  alias include? key?
  alias member? key?

  # rb_hash_fetch_m: the kernel reads the block of this frame.
  def fetch(key, default = (none = true; nil))
    return Primitive.zr_hash_fetch1(self, key) if none

    Primitive.zr_warn_here_m("block supersedes default value argument") if block_given?
    Primitive.zr_hash_fetch2(self, key, default)
  end

  def keys = Primitive.zr_hash_keys(self)
  def values = Primitive.zr_hash_values(self)
  def to_a = Primitive.zr_hash_to_a(self)
end
