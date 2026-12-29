# frozen_string_literal: true

# Comparable over `<=>`.
module Comparable
  # A `<=>` that calls `==` (Kernel's does) returns nil, so the two
  # never call each other in a loop.
  def ==(other)
    return true if equal?(other)
    return false if Primitive.zr_recursive_enter(self, :==)

    begin
      c = self <=> other
      c.nil? ? false : Primitive.zr_cmpint(c, self, other) == 0
    ensure
      Primitive.zr_recursive_leave(self, :==)
    end
  end

  def <(other) = Comparable.cmp(self, other) < 0
  def <=(other) = Comparable.cmp(self, other) <= 0
  def >(other) = Comparable.cmp(self, other) > 0
  def >=(other) = Comparable.cmp(self, other) >= 0

  # cmp_between: `<=>` against each bound, never the receiver's own
  # operators.
  def between?(low, high) = Comparable.cmp(self, low) >= 0 && Comparable.cmp(self, high) <= 0

  # One argument must be a Range, as cmp_clamp reads it; two are the
  # bounds, either of them nil.
  def clamp(low, high = (one = true))
    if one
      range = Primitive.zr_range_operand(low)
      unless range
        shown = case low
                when nil then +"nil"
                when true then +"true"
                when false then +"false"
                else low.class
                end
        raise TypeError, "wrong argument type #{shown} (expected Range)"
      end
      low = Primitive.zr_range_begin(range)
      high = Primitive.zr_range_end(range)
      raise ArgumentError, +"cannot clamp with an exclusive range" if Primitive.zr_range_excl(range) && !high.nil?
    end
    if !low.nil? && !high.nil? && Comparable.cmp(low, high) > 0
      raise ArgumentError, +"min argument must be less than or equal to max argument"
    end
    unless low.nil?
      c = Comparable.cmp(self, low)
      return self if c == 0
      return low if c < 0
    end
    return high if !high.nil? && Comparable.cmp(self, high) > 0

    self
  end

  # cmpint over `<=>`. It takes both sides, not self, so that a method
  # of Comparable bound to any object reports the comparison that failed.
  def self.cmp(left, right)
    Primitive.attr! :hidden
    Primitive.zr_cmp_plain(left, right) || Primitive.zr_cmpint(left <=> right, left, right)
  end
end

class Numeric
  include Comparable
end

class String
  include Comparable
end
