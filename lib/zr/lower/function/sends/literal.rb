# frozen_string_literal: true

# `Sends` of `max`, `min`, `hash` and `include?` to an Array literal.

module Zr
  class Lower
    class Function
      module Sends
        # @type instance: Function

        # The most elements of a `max` or a `min`, and of an `include?`, that
        # the site compares by itself.
        COMPARED = 4
        LISTED = 8

        private

        # `[a, b].max` and the others of `Hir::LiteralSend`. While the four
        # methods are ruby's own, no Array is made: the elements are in record
        # slots, and the site or one kernel function gives the answer. A site
        # that runs one time only does it with an Array.
        #: (Hir::LiteralSend node) -> String
        def literal_send(node)
          items = node.general.stmts.first
          array = items.value if items.is_a?(Hir::Assign)
          return expr(node.general) if one_time? || !array.is_a?(Hir::ArrayLit) || array.frozen

          elements = array.elements
          listed = node.name == :include? && Literals.table?(elements)
          values = listed ? Literals.sent_values(node).last(1) : Literals.sent_values(node)
          staged(values) do |address, base|
            at_node(node)
            words = values.each_index.map { |i| @f.fetch("i64", @rec, value_offset(base + i)) }
            done, (result,) = @f.block(["i64"]) #: [String, [String]]
            made = @f.aside(@f.label)
            case node.name
            when :hash then literal_hash(elements.size, address, made, done)
            when :include?
              listed ? listed_include(array, words.fetch(0), made, done) : literal_include(elements.size, address, made, done)
            else literal_extreme(node.name, words, address, made, done)
            end
            switch(made)
            ary = listed ? expr(array) : kernel("zr_ary_of", imm(elements.size), address)
            value = send_literal(node, ary, value_offset(base + values.size - 1))
            @f.jump(done, [value]) unless @f.terminated?
            switch(done)
            result
          end
        end

        # The send of `node` to the Array `ary` of its elements, with the
        # argument at the offset `at` in the record. A site under `using`
        # does each step of its own, with the refinements in use there.
        #: (Hir::LiteralSend node, String ary, Integer at) -> String
        def send_literal(node, ary, at)
          *steps, choice = node.general.stmts
          slow = choice.no if choice.is_a?(Hir::If)
          unless slow.is_a?(Hir::Send) && slow.using
            return checked(kernel("zr_literal_sent", sym_word(node.name), ary, imm(steps.size - 1), @f.iadd(@rec, imm(at))))
          end

          steps.each_with_index do |step, i|
            next unless step.is_a?(Hir::Assign)

            write_local(slot_at(step), step.depth, i.zero? ? ary : @f.fetch("i64", @rec, at), step.name)
          end
          expr(choice)
        end

        # The greatest of the values `words`, or the least. Two to four small
        # Integers compare here.
        #: (Symbol name, Array[String] words, String address, String made, String done) -> void
        def literal_extreme(name, words, address, made, done)
          if words.size.between?(2, COMPARED)
            quick = @f.label
            other = @f.aside(@f.label)
            whole = @f.icmp("ne", @f.band(words.reduce { |all, word| @f.band(all, word) }, imm(1)), imm(0))
            @f.brif(@f.band(whole, gates_clear("GATE_LITERAL_SEND", "GATE_CMP")), quick, other)
            switch(quick)
            better = name == :max ? "sgt" : "slt"
            @f.jump(done, [words.reduce { |best, word| @f.csel(@f.icmp(better, word, best), word, best) }])
            switch(other)
          end
          proceed(gate_clear("GATE_LITERAL_SEND"), made)
          @f.jump(done, [checked(kernel("zr_literal_extreme", imm(words.size), address, imm(name == :max ? 0 : -1)))])
        end

        # The hash of `count` values, if no `hash` in Ruby code has to answer.
        #: (Integer count, String address, String made, String done) -> void
        def literal_hash(count, address, made, done)
          proceed(gate_clear("GATE_LITERAL_SEND"), made)
          hash = kernel("zr_quiet_hash", imm(count), address, imm(1))
          proceed(@f.icmp("ne", hash, @qnil), made)
          @f.jump(done, [hash])
        end

        #: (Integer count, String address, String made, String done) -> void
        def literal_include(count, address, made, done)
          proceed(gate_clear("GATE_LITERAL_SEND"), made)
          @f.jump(done, [checked(kernel("zr_literal_include", imm(count), address))])
        end

        # Whether the value `word` is one of the literals of `array`. A few
        # Symbols, whose `==` is identity, or small Integers compare here. For
        # others the site keeps one Array.
        #: (Hir::ArrayLit array, String word, String made, String done) -> void
        def listed_include(array, word, made, done)
          values = array.elements.map { |element| Literals.value(element) }
          few = values.size <= LISTED
          if few && values.all?(Symbol)
            proceed(gates_clear("GATE_LITERAL_SEND", "GATE_SYM_EQ"), made)
            return listed_words(values.map { |name| sym_value(name) }, word, done)
          end
          if few && values.all?(Integer)
            other = @f.aside(@f.label)
            proceed(@f.band(fixnum?(word), gates_clear("GATE_LITERAL_SEND", "GATE_EQ")), other)
            listed_words(values.map { |n| imm((n << 1) | 1) }, word, done)
            switch(other)
          end
          proceed(gate_clear("GATE_LITERAL_SEND"), made)
          kept = kept_literal { |cell| kernel("zr_literal_keep", cell, expr(array)) }
          texts = array.elements.any? { |element| element.is_a?(Hir::Literal) && element.value.is_a?(String) }
          found = checked(kernel("zr_literal_among", kept, word, imm(texts ? 1 : 0)))
          proceed(@f.icmp("ne", found, @qnil), made)
          @f.jump(done, [found])
        end

        # Goes to `done` with whether `word` is one of `words`.
        #: (Array[String] words, String word, String done) -> void
        def listed_words(words, word, done)
          found = @f.label
          words.each { |one| proceed(@f.icmp("ne", word, one), found) }
          @f.jump(done, [imm(@l.const("QFALSE"))])
          switch(found)
          @f.jump(done, [imm(@l.const("QTRUE"))])
        end
      end
    end
  end
end
