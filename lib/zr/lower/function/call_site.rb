# frozen_string_literal: true

module Zr
  class Lower
    class Function
      # The values that the paths of one send site share: the call `node`,
      # the site's cache cell `cc`, the receiver `recv`, the staged
      # arguments `argv`, and the blocks that take the result. `merge` takes
      # the result of a call, which can be `undef` for a pending unwind.
      # `done` takes a value that a path made in place, which cannot. A
      # path that has no cell (`opt_send`), no arguments or no call leaves
      # `cc`, `argv` or `merge` nil.
      CallSite = Data.define(:node, :cc, :recv, :argv, :merge, :done)

      # The defaults are in a reopened class, not in the block of
      # `Data.define`, so that the type check
      # (sig/zr/lower/function/call_site.rbs) sees them in the class that
      # they belong to.
      class CallSite
        def initialize(node:, recv:, done:, cc: nil, argv: nil, merge: nil) = super
      end
    end
  end
end
