# frozen_string_literal: true

require_relative "../../lib/zr/ir/passes/versions"
require_relative "ir_interp"

module Zr
  module Test
    # A run of one function in the interpreter that asks `Versions::Facts` at
    # each instruction what it knows of the result, and compares this with
    # the result. The facts are the ones of the way that the run takes.
    class FactCheck < IR::Interp
      Versions = IR::Passes::Versions
      Facts = Versions::Facts

      # What the facts said and the run did not do.
      attr_reader :wrong
      # The number of results that had a fact, by operation.
      attr_reader :known

      # `others`: the functions that `function` calls.
      def initialize(function, others, data:)
        super([function, *others], data: data)
        @types_of = types_of(function)
        @terms = Versions::Terms.new(function)
        @wrong = []
        @known = Hash.new(0)
        @facts = Facts.new(@terms)
      end

      # A fact about the parameter `v` that holds in the next run.
      def tell(v, fact) = @facts.hold(@terms.leaf(v), fact)

      private

      def run_block(block, frame, types)
        @block = block if types.equal?(@types_of)
        super
      end

      def step(frame, types, inst)
        super
        return unless types.equal?(@types_of)

        @facts.pass(inst)
        inst.results.first(1).each { |v| check(frame, v, inst.op) }
      end

      # The way out of `@block`: what its branch shows, and the facts of the
      # arguments for the parameters.
      def jump(frame, types, target)
        return super unless types.equal?(@types_of)

        last = @block.insts.last
        @facts.learn(@facts.term(last.args[0]), !read(frame, last.args[0]).zero?) if last.op == :brif
        passed = target[1].map { |a| @facts.known(@facts.term(a)) }
        block = super
        # The block makes its values again, and what is known is of the old ones.
        @facts = Facts.new(@terms) if again?(block)
        block.params.each_with_index do |(v, _), n|
          @facts.hold(@terms.leaf(v), passed[n]) if passed[n]
          check(frame, v, :parameter)
        end
        block
      end

      # Whether the facts say something of a value that `block` makes.
      def again?(block)
        made = block.params.map(&:first) + block.insts.flat_map(&:results)
        return true if made.any? { |v| @facts.now.key?(v) }

        leaves = made.map { |v| @terms.leaf(v) }
        [@facts.values, @facts.words].any? { |facts| facts.each_key.any? { |t| @terms.leaves[t].intersect?(leaves) } }
      end

      def check(frame, v, op)
        fact = @facts.known(@facts.term(v)) or return
        @known[op] += 1
        value = read(frame, v)
        set, clear, number = fact
        bits = (value & Facts::LOW) | (value.zero? ? 0 : Facts::NONZERO)
        return if (set & ~bits).zero? && (clear & bits).zero? && (number.nil? || number == value)

        @wrong << "#{v} (#{op}) is #{value}, and the fact says #{fact.inspect}"
      end
    end
  end
end
