# frozen_string_literal: true

require_relative "../hir"

module Zr
  class Lower
    # How an Array or Hash literal gets its values.
    #
    # If all of them are literals too, the site makes the object with one
    # call, from a table that the compiler writes
    # (lib/zr/runtime/kernel/literal.rb). Any other literal runs its values
    # into record slots first. A long one does this in parts, and each part
    # goes into the object before the next one runs. So a frame never keeps
    # thousands of slots, which each collection reads and which make work
    # for the compiler at each call. The parts are the ones that CRuby's
    # compiler makes (pm_compile_array_node, pm_compile_hash_elements),
    # because a program can see them: a key's own `hash` runs when its part
    # goes into the Hash.
    module Literals
      module_function

      # The most values of one part.
      PART = 256
      # From this many literals in a row, they are a part of their own: the
      # values of an Array, and the pairs of a Hash after its first ones.
      ROW = 64
      PAIRS = 2048
      # The most bytes of a String in a table (LITERAL_BYTES_MAX).
      TEXT = 8191

      # Whether each of `nodes` has a word in a table.
      #: (Array[Hir::node?] nodes) -> bool
      def table?(nodes)
        !nodes.empty? && nodes.all? { |n| fixed?(n) || short_text?(n) }
      end

      # Whether `node` is a String literal that a table can hold.
      #: (Hir::node? node) -> bool
      def short_text?(node)
        return false unless node.is_a?(Hir::Literal) && node.chilled != :debug

        text = node.value
        text.is_a?(String) && text.bytesize <= TEXT
      end

      # The elements of the Array literal that `node` sends to, and then
      # the argument, if there is one.
      #: (Hir::LiteralSend node) -> Array[Hir::node?]
      def sent_values(node)
        array, *argument = node.general.stmts.filter_map { |step| step.value if step.is_a?(Hir::Assign) }
        array.is_a?(Hir::ArrayLit) ? [*array.elements, *argument] : argument
      end

      # Whether the part `node` of an interpolation is a literal, with its text
      # in a table.
      #: (Hir::node node) -> bool
      def text?(node) = node.is_a?(Hir::Literal) && (text = node.value).is_a?(String) && text.bytesize <= TEXT

      # Whether each run gives the one same object for `node`, and that has a
      # word in a table: an immediate, or a shared frozen String.
      #: (Hir::node? node) -> bool
      def fixed?(node)
        return node.shared == true && node.value.bytesize <= TEXT if node.is_a?(Hir::FrozenString)
        return false unless node.is_a?(Hir::Literal)

        case (v = node.value)
        when Integer then v.bit_length < 63
        when Float then flonum?(v)
        when Symbol, nil, true, false then true
        else false
        end
      end

      # The names of the keys of a Hash literal, given as one flat list of
      # its pairs, if they are all Symbols and all different.
      #: (Array[Hir::node?] pairs) -> Array[Symbol]?
      def names(pairs)
        names = pairs.each_slice(2).filter_map { |key, _| key.value if key.is_a?(Hir::Literal) && key.value.is_a?(Symbol) } #: Array[Symbol]
        names if names.size * 2 == pairs.size && names.uniq.size == names.size
      end

      # The nodes of the keys, if each is a literal with one object
      # (`fixed?`), and they are all different.
      #: (Array[Hir::node?] pairs) -> Array[Hir::node?]?
      def keys(pairs)
        keys = pairs.each_slice(2).map(&:first)
        keys if keys.all? { |key| fixed?(key) } && keys.uniq { |key| value(key) }.size == keys.size
      end

      # The value of a literal.
      #: (Hir::node? node) -> untyped
      def value(node)
        literal = node #: Hir::Literal | Hir::FrozenString
        literal.value
      end

      # Whether the double `v` fits a flonum.
      #: (Float v) -> bool
      def flonum?(v)
        b = [v].pack("E").unpack1("Q<") #: Integer
        top = (b >> 60) & 7
        b.zero? || (b != 0x3000000000000000 && (top == 3 || top == 4))
      end

      # The parts of an Array literal that has no splat.
      #: (Array[Hir::node?] elements) -> Array[Array[Hir::node?]]
      def array_parts(elements) = table?(elements) ? [elements] : cut(elements, 1, ROW)

      # The parts of a Hash literal, with the pairs as one flat list. A
      # `**value`, with the nil that follows it, is a part of its own.
      #: (Array[Hir::node?] pairs) -> Array[Array[Hir::node?]]
      def hash_parts(pairs) = table?(pairs) ? [pairs] : cut(pairs, 2, PAIRS)

      # Cuts `values`, of which each `step` belong together, into parts. A
      # row of `row` literals is a part, if it is not at the end. In a long
      # Hash, so are the literals that it starts with.
      #: (Array[Hir::node?] values, Integer step, Integer row) -> Array[Array[Hir::node?]]
      def cut(values, step, row)
        size = values.size / step
        fixed = Array.new(size) { |i| fixed?(values[i * step]) && fixed?(values[(i * step) + step - 1]) }
        head = step == 2 && values.size > PART
        parts = [] #: Array[Array[Hir::node?]]
        add = lambda do |from, to|
          part = values.slice(from * step, (to - from) * step)
          parts << part if part && to > from
        end
        from = at = 0
        while at < size
          if fixed[at] && (at.zero? || !fixed[at - 1])
            stop = at + 1
            stop += 1 while fixed[stop]
            if (head && at.zero?) || (stop - at >= row && at + row < size)
              add.call(from, at)
              add.call(at, stop)
              from = at = stop
              next
            end
          end
          at += 1
          if values[(at - 1) * step].is_a?(Hir::HashSplat)
            add.call(from, at - 1)
            add.call(at - 1, at)
            from = at
          elsif (at - from) * step >= PART
            add.call(from, at)
            from = at
          end
        end
        add.call(from, size)
        parts
      end
    end
  end
end
