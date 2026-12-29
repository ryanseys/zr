# frozen_string_literal: true

module Zr
  class Lower
    class Function
      # A loop that encloses the code being lowered: its head (the test,
      # and the target of `next`), its body (the target of `redo`), its
      # exit block (the target of `break`, which takes the loop's value),
      # the number of regions open at its start, and the number of record
      # `slots` in use there. A jump out of the loop runs the ensures of
      # the regions above that depth, and frees the slots above. An inline
      # `map` or `select` also has a step: the block that takes the value
      # of each run of the body (its last value, or the value of `next`)
      # and then goes to the head.
      Loop = Data.define(:head, :body, :done, :depth, :slots, :step)

      # The default of `step` is in a reopened class, not in the block of
      # `Data.define`, so that the type check
      # (sig/zr/lower/function/loop.rbs) sees it in the class that it
      # belongs to.
      class Loop
        def initialize(head:, body:, done:, depth:, slots:, step: nil) = super
      end
    end
  end
end
