# frozen_string_literal: true

require_relative "hints"

module Zr
  module Hir
    # Which kinds of numbers the operators of a unit get: a guess from the
    # code alone, by name. The lowering reads it to choose the common way
    # at an operator, on two small Integers or on two doubles. A wrong
    # guess costs time, and no more: each way tests its operands.
    #
    # All that holds values in the unit is a Place: a local, the instance
    # variables of one name, the results of the methods of one name, an
    # argument of them, the elements of an Array. A value takes its kinds
    # along from place to place, whatever the order of the code and
    # whichever object runs it (`Reader` finds the ways). So one pass over
    # the tree is enough, and a program of any size takes linear time.
    class Kinds
      # @rbs @operands: Hash[Node, [Reader::value, Reader::value]]
      # @rbs @scopes: Hash[Node, Hash[Symbol, Place]]

      INTEGER = 1
      FLOAT = 2

      # The kinds of the values that one place can hold.
      class Place
        # @rbs @uses: Array[Place | Operation]
        # @rbs @same: Place?
        # @rbs @elements: Place?

        attr_reader :kinds #: Integer
        attr_reader :uses
        # Whether an operator makes a value of the place.
        attr_accessor :made #: bool
        # Whether an operator reads the place.
        attr_accessor :read #: bool

        #: () -> void
        def initialize
          @kinds = 0
          @uses = []
          @same = nil
          @elements = nil
          @made = false
          @read = false
        end

        # Whether a local of this place is best kept as a double: one
        # operator makes a Float for it, and another reads it.
        #: () -> bool
        def double? = @made && @read && @kinds.anybits?(FLOAT)

        # Adds `kinds`. Gives the place when it did not have them all.
        #: (Integer kinds) -> Place?
        def add(kinds)
          return if @kinds | kinds == @kinds

          @kinds |= kinds
          self
        end

        # What the kinds of `place`, which goes here, change here.
        #: (Place place) -> Place?
        def hear(place) = add(place.kinds)

        # The values of this place go to `other` too, so both can be the
        # same Array.
        #: (Place other) -> void
        def feed(other)
          return if equal?(other)

          @uses << other
          share(other)
        end

        # The place of what the Arrays and Hashes in this place hold.
        #: () -> Place
        def elements = holder.held

        # `other` can have the same Array as this place, so one place has
        # the elements of both.
        #: (Place other) -> void
        def share(other)
          mine = holder
          theirs = other.holder
          return if mine.equal?(theirs)

          theirs.join(mine)
        end

        protected

        # The place that keeps the elements for all that share them.
        #: () -> Place
        def holder
          place = self #: Place
          while (above = place.same)
            place = above
          end
          @same = place unless equal?(place)
          place
        end

        attr_reader :same #: Place?

        #: () -> Place
        def held = @elements ||= Place.new

        # Leaves its elements to `other`.
        #: (Place other) -> void
        def join(other)
          @same = other
          mine = @elements
          return unless mine

          @elements = nil
          other.take(mine)
        end

        #: (Place elements) -> void
        def take(elements)
          own = @elements
          return @elements = elements unless own

          own.feed(elements)
          elements.feed(own)
        end
      end

      # An arithmetic operator: with a Float operand the result is a Float,
      # and with two Integers an Integer.
      class Operation
        # @rbs @left: Reader::value
        # @rbs @right: Reader::value

        attr_reader :result #: Place

        #: (Reader::value left, Reader::value right) -> void
        def initialize(left, right)
          @left = left
          @right = right
          @result = Place.new
          @result.made = true
          [left, right].each { |value| value.uses << self if value.is_a?(Place) }
          hear(nil)
        end

        #: (Place? _place) -> Place?
        def hear(_place)
          left = Kinds.of(@left)
          right = Kinds.of(@right)
          @result.add(((left | right) & FLOAT) | (left & right & INTEGER))
        end

        # Whether the receiver is no number that the unit's code shows.
        #: () -> bool
        def foreign? = Kinds.of(@left).zero?
      end

      # The kinds of a value, as `Reader#read` gives it.
      #: (Reader::value value) -> Integer
      def self.of(value)
        case value
        when Integer then value
        when Place then value.kinds
        else 0
        end
      end

      # The kinds move along the ways from `places` until none changes.
      #: (Array[Place] places) -> void
      def self.settle(places)
        until places.empty?
          place = places.pop #: Place
          place.uses.each do |use|
            changed = use.hear(place)
            places << changed if changed
          end
        end
      end

      # `body` is the unit's tree, and `hints` what it defines. A unit where
      # no Float is in sight is not read.
      #: (Hir::node? body, Hints hints) -> void
      def initialize(body, hints)
        reader = Reader.new(hints)
        reader.read_all(body) if hints.floats?
        @operands = reader.operands
        @scopes = reader.owned
      end

      # The kinds of the receiver and of the argument of the operator that
      # `node` sends, each a sum of INTEGER and FLOAT, or 0 when the code
      # does not tell.
      #: (Node node) -> [Integer, Integer]
      def operands(node)
        left, right = @operands[node]
        [Kinds.of(left), Kinds.of(right)]
      end

      # `made`, which the lowering builds for `node`, sends its operator.
      #: (untyped made, untyped node) -> void
      def adopt(made, node)
        operands = @operands[node]
        @operands[made] = operands if operands
      end

      # The locals of the def or the block `node` that are best kept as
      # doubles (`Place#double?`).
      #: (Node? node) -> Array[Symbol]
      def doubles(node)
        places = node && @scopes[node]
        return [] unless places

        places.filter_map { |name, place| name if place.double? }
      end
    end
  end
end

require_relative "kinds/reader"
