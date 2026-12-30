# frozen_string_literal: true

module Zr
  module Hir
    class Kinds
      # What the core's own methods give and yield, by name alone, for
      # `Reader`. A name that is not here gives nothing that is known.
      # @rbs module-self: Reader
      module CoreCalls
        # The ivars of Reader that this module reads (reader.rb):
        # @rbs @class: Symbol?
        # @rbs @made: Array[[Symbol, Array[Reader::value], Hash[Symbol, Reader::value]]]

        # The methods that give one kind of number, whatever the receiver.
        GIVEN = {
          FLOAT => Hints::FLOATS,
          INTEGER => %i[to_i to_int Integer size length count bytesize ord hash index rindex find_index <=> getbyte bit_length gcd lcm pred
                        succ object_id round floor ceil truncate]
        }.flat_map { |kinds, names| names.map { |name| [name, kinds] } }.to_h.freeze #: Hash[Symbol, Integer]
        # Those that give a number like the receiver when they get the
        # digits to keep.
        ROUNDED = %i[round floor ceil truncate].freeze #: Array[Symbol]
        # The methods that give the receiver, or another object of the same
        # kind or with the same elements.
        SAME = %i[
          abs magnitude -@ +@ dup clone freeze itself clamp each each_index each_entry each_pair each_value reverse_each times upto downto step
          tap sort sort_by sort! sort_by! select filter reject select! filter! reject! keep_if delete_if reverse reverse! shuffle shuffle!
          rotate rotate! take drop take_while drop_while compact compact! uniq uniq! to_a to_h entries values slice slice! each_slice each_cons
          transpose partition flatten lazy product combination permutation cycle replace concat map collect each_with_index with_index
        ].to_h { |name| [name, true] }.freeze #: Hash[Symbol, bool]
        # The methods that give an element, and those of them that give an
        # Array of some when they get a count.
        ELEMENT = %i[[] first last at fetch dig pop shift sample min max min_by max_by find detect delete_at delete sum inject reduce]
                  .to_h { |name| [name, true] }.freeze #: Hash[Symbol, bool]
        COUNTED = %i[first last pop shift sample min max].freeze #: Array[Symbol]
        # The methods whose arguments become elements. They give the
        # receiver.
        ADDED = %i[<< push append unshift prepend insert add fill].freeze #: Array[Symbol]
        # The methods whose result holds what the block gives.
        MAPPED = %i[map collect map! collect! flat_map filter_map with_index each_with_index].freeze #: Array[Symbol]
        # The methods that carry the block's result to its next run.
        CARRIED = %i[inject reduce].freeze #: Array[Symbol]
        # What each parameter of a block gets. The methods that are not here
        # give an element.
        YIELDED = {
          times: %i[count], each_index: %i[count], new: %i[count], upto: %i[bounds], downto: %i[bounds], step: %i[bounds],
          each_with_index: %i[element count], with_index: %i[element count], each_with_object: %i[element argument],
          inject: %i[carried element], reduce: %i[carried element], tap: %i[receiver], then: %i[receiver], yield_self: %i[receiver],
          loop: [] #: Array[Symbol]
        }.freeze #: Hash[Symbol, Array[Symbol]]

        private

        # What the core's method `name` gives each parameter of its block.
        # `carried` is the place of the block's own results.
        #: (Symbol name, Reader::value recv, Array[Reader::value] values, Place carried) -> Array[Reader::value]
        def core_yields(name, recv, values, carried)
          YIELDED.fetch(name, %i[element]).map do |what|
            case what
            when :count then INTEGER
            when :bounds then either(recv, elements(recv), *values)
            when :argument then values.first
            when :receiver then recv
            when :carried then flow(values.first || elements(recv), carried)
            else elements(recv)
            end
          end
        end

        # What the core's method `name` gives, called on `recv` with
        # `values`. `ran` is the place of the block's results, or nil.
        #: (Symbol name, Reader::value recv, Array[Reader::value] values, Place? ran) -> Reader::value
        def core_call(name, recv, values, ran)
          return mapped(ran) if ran && MAPPED.include?(name)
          return added(recv, values) if ADDED.include?(name)
          return recv if (COUNTED.include?(name) && values.any?) || (name == :[] && values.size == 2)
          return element(name, recv, values, ran) if ELEMENT.key?(name)
          return GIVEN[name] if GIVEN.key?(name) && !(ROUNDED.include?(name) && values.any?)
          return recv if SAME.key?(name) || ROUNDED.include?(name)

          case name
          when :[]= then added(recv, values.last(1)) && values.last
          when :then, :yield_self then ran
          when :each_with_object then values.first
          # A Float, or a number like the argument.
          when :rand then values.empty? ? FLOAT : either(values.first, elements(values.first))
          end
        end

        #: (Symbol name, Reader::value recv, Array[Reader::value] values, Place? ran) -> Reader::value
        def element(name, recv, values, ran)
          case name
          when :sum, :inject, :reduce, :fetch then either(elements(recv), ran, values.last)
          else elements(recv)
          end
        end

        # A new Array of what the block gives.
        #: (Place ran) -> Place
        def mapped(ran)
          place = Place.new
          ran.feed(place.elements)
          place
        end

        #: (Reader::value recv, Array[Reader::value] values) -> Reader::value
        def added(recv, values)
          held = elements(recv)
          values.each { |value| flow(value, held) } if held
          recv
        end

        # `Array.new(count, value)`, `Array.new(count) { value }` and
        # `Hash.new(value)`, or an object of a class of the unit.
        #: (Send node, Array[Reader::value] values, Hash[Symbol, Reader::value] keywords, Place? ran) -> Place?
        def make(node, values, keywords, ran)
          klass = node.recv
          name = klass.is_a?(ConstRead) ? klass.name : @class
          unless %i[Array Hash].include?(name)
            @made << [name, values, keywords] if name
            return
          end

          place = ran ? mapped(ran) : Place.new
          flow(name == :Hash ? values.first : values[1], place.elements)
          place
        end
      end
    end
  end
end
