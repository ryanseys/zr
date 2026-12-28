# frozen_string_literal: true

require_relative "../../ir/record"

module Zr
  module Backend
    module Native
      # Finds which word of the function's record (`IR::RecordWords`) holds
      # the same value as a register, at each point. The lowering writes each
      # value that must live across a call to a word of the record, so a value
      # that loses its register can be read again from there, and needs no
      # store of its own.
      #
      # This is a forward analysis over pairs of a value and a word. A store
      # makes one pair and ends every other pair of its word. A call ends
      # the pairs of the words that it can write. A definition ends the pairs
      # of its value, because a loop makes the value again. At a join, a pair
      # holds when it holds on every edge, and a parameter of the block is in
      # a word when each argument that an edge passes for it is in that word.
      #
      # A set of pairs is a mask, so a step of the analysis is a few integer
      # operations.
      class Homes
        # @rbs @f: IR::Function
        # @rbs @words: IR::RecordWords
        # @rbs @bits: Hash[String, Hash[Integer, Integer]]
        # @rbs @of_word: Hash[Integer, Integer]
        # @rbs @into: Hash[String, Array[[String, Array[String]]]]
        # @rbs @starts: Hash[String, Integer]
        # @rbs @leaves: Hash[String, Integer]
        # @rbs @all: Integer

        # The analysis for the values `names`, or nil when the function has
        # no record that `RecordWords` can follow.
        #: (IR::Function f, Array[String] names) -> Homes?
        def self.of(f, names)
          return if names.empty? || f.record.nil?

          words = IR::RecordWords.new(f)
          new(f, words, names) if words.usable? && !words.events.empty?
        end

        #: (IR::Function f, IR::RecordWords words, Array[String] names) -> void
        def initialize(f, words, names)
          @f = f
          @words = words
          pair(followed(names))
          solve
        end

        # The pairs that hold at the start and at the end of a block, as a
        # mask. The caller steps from the first through the block.
        #: (String block) -> Integer
        def start(block) = @starts.fetch(block, 0)
        #: (String block) -> Integer
        def leave(block) = @leaves.fetch(block, 0)

        # The events of the block (`IR::RecordWords#events`).
        #: (String block) -> Array[untyped]?
        def events(block) = @words.events[block]

        # The pairs that hold after the event `e`, when `marks` hold before.
        #: (Integer marks, Array[untyped] e) -> Integer
        def step(marks, e)
          if e[0] == :store
            of_word = @of_word[e[2]] or return marks
            made = @bits[e[1].args[0]]&.[](e[2])
            marks &= ~of_word
            made ? marks | made : marks
          elsif e[0] == :call
            marks & ~written(e[3])
          else
            marks
          end
        end

        # The offset of a word that holds `name` when `marks` hold, or nil.
        #: (String name, Integer marks) -> Integer?
        def word(name, marks)
          @bits[name]&.each { |n, bit| return @words.offsets[n] if marks.anybits?(bit) }
          nil
        end

        # The slot of the record.
        #: () -> String
        def slot
          record = @f.record #: IR::Record
          record.slot
        end

        private

        # The values to follow: `names`, and each value that an edge passes
        # to a parameter among them.
        #: (Array[String] names) -> Hash[String, true]
        def followed(names)
          @into = {}
          place = {} #: Hash[String, [String, Integer]]
          @f.blocks.each do |b|
            b.params.each_with_index { |(v, _), k| place[v] = [b.name, k] }
            b.insts.last&.targets&.each { |to, args| (@into[to] ||= []) << [b.name, args] }
          end
          @place = place
          found = {} #: Hash[String, true]
          work = names.dup
          while (v = work.pop)
            next if found.key?(v)

            found[v] = true
            block, k = place[v]
            next unless block

            @into[block]&.each { |_, args| work << args[k] if args[k] }
          end
          found
        end

        # Numbers the pairs: a value and a word that a store puts it in, and
        # a parameter and a word that holds one of its arguments.
        #: (Hash[String, true] names) -> void
        def pair(names)
          words = {} #: Hash[String, Integer]
          @words.events.each_value do |events|
            events.each do |kind, i, n, _|
              next unless kind == :store && names.key?(i.args[0])

              words[i.args[0]] = words.fetch(i.args[0], 0) | (1 << n)
            end
          end
          params = names.keys.select { |v| @place.key?(v) }
          loop do
            moved = false
            params.each do |v|
              block, k = @place.fetch(v)
              was = words.fetch(v, 0)
              now = (@into[block] || []).reduce(was) { |mask, (_, args)| args[k] ? mask | words.fetch(args[k], 0) : mask }
              next if now == was

              words[v] = now
              moved = true
            end
            break unless moved
          end
          count = 0
          @of_word = Hash.new(0)
          @bits = words.transform_values do |mask|
            bits = {} #: Hash[Integer, Integer]
            n = 0
            until mask.zero?
              if mask.odd?
                bits[n] = 1 << count
                @of_word[n] |= 1 << count
                count += 1
              end
              mask >>= 1
              n += 1
            end
            bits
          end
          @of_word.default = nil
          @all = (1 << count) - 1
        end

        # The pairs of the words in the mask `words`.
        #: (Integer words) -> Integer
        def written(words)
          return 0 if words.zero?

          (@written ||= {})[words] ||= @of_word.sum { |n, bits| words[n] == 1 ? bits : 0 }
        end

        # Repeats over the blocks until nothing changes. It starts from
        # "every pair holds" for a block that it did not come to yet, so a
        # pair that a loop keeps is found.
        #: () -> void
        def solve
          order = @f.analysis.rpo
          preds = @f.analysis.preds
          steps = order.to_h { |b| [b.name, transfer(b)] }
          @starts = {}
          @leaves = {}
          entry = @f.entry_block.name
          loop do
            moved = false
            order.each do |b|
              name = b.name
              ended, kept, made = steps.fetch(name)
              start = name == entry ? 0 : preds.fetch(name).reduce(@all) { |mask, p| mask & @leaves.fetch(p, @all) }
              start = (start & ~ended) | (name == entry ? 0 : arrivals(b))
              leave = (start & kept) | made
              next if @starts[name] == start && @leaves[name] == leave

              @starts[name] = start
              @leaves[name] = leave
              moved = true
            end
            break unless moved
          end
        end

        # What the block does to the pairs: the ones of the values that it
        # defines end at its start; then the pairs that it keeps, and the
        # ones that it makes.
        #: (IR::Block b) -> [Integer, Integer, Integer]
        def transfer(b)
          ended = 0
          b.params.each { |v, _| @bits[v]&.each_value { |bit| ended |= bit } }
          b.insts.each { |i| i.results.each { |v| @bits[v]&.each_value { |bit| ended |= bit } } }
          kept = @all
          made = 0
          @words.events[b.name]&.each do |e|
            kept = step(kept, e)
            made = step(made, e)
          end
          # `step` adds what a store makes to both. It is in `made`.
          [ended, kept, made]
        end

        # The pairs of the parameters of `b` that hold on each edge into it.
        #: (IR::Block b) -> Integer
        def arrivals(b)
          found = 0
          edges = @into[b.name] or return 0
          b.params.each_with_index do |(v, _), k|
            @bits[v]&.each do |n, bit|
              found |= bit if edges.all? do |from, args|
                leaves = @leaves.fetch(from, @all)
                own = args[k] == v ? bit : @bits[args[k]]&.[](n)
                own && leaves.anybits?(own)
              end
            end
          end
          found
        end
      end
    end
  end
end
