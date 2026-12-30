# frozen_string_literal: true

module Zr
  class Lower
    class Function
      # The keywords that a call gave, as a prologue reads them: a Hash (or
      # nil) in the record at `hash_at`, or the values of the keyword table
      # `table` (0 for none) after the `count` positional arguments at `argv`.
      # `shape` is the def's cell that keeps the column of each of its
      # keywords in the last table (`zr_kw_shape`).
      # @rbs skip -- typed in sig/zr/lower/function/keyword_args.rbs
      KeywordArgs = Data.define(:hash_at, :table, :count, :argv, :shape)
    end
  end
end
