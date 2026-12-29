# frozen_string_literal: true

require_relative "node"

module Zr
  module Hir
    # What a unit's code tells of the methods that its calls find: a guess,
    # by name alone. The lowering reads it to choose which of two paths at a
    # site is the common one. A wrong guess costs time, and no more: the
    # site tests its receiver on each path.
    class Hints
      # @rbs @accessors: Hash[Symbol, bool]
      # @rbs @methods: Hash[Symbol, bool]
      # @rbs @numeric: Hash[Symbol, bool]
      # @rbs @floats: bool

      # What the calls that define accessors add to each name.
      ACCESSORS = { attr_reader: [""], attr: [""], attr_writer: ["="], attr_accessor: ["", "="] }.freeze #: Hash[Symbol, Array[String]]
      # The classes whose instances can be small Integers.
      NUMERIC = %i[Integer Numeric Comparable Object Kernel BasicObject].freeze #: Array[Symbol]
      # The calls whose result is a Float, whatever their receiver.
      FLOATS = %i[
        to_f fdiv Float clock_gettime sqrt cbrt sin cos tan asin acos atan atan2 sinh cosh tanh exp log log2 log10 hypot erf gamma
      ].freeze #: Array[Symbol]
      # The constants of the core that are Floats, by their scope.
      FLOAT_CONSTANTS = { Float: %i[INFINITY NAN EPSILON MAX MIN], Math: %i[PI E] }.freeze #: Hash[Symbol, Array[Symbol]]

      # Whether `node` reads a constant that is a Float.
      #: (ConstRead node) -> bool
      def self.float_constant?(node)
        scope = node.scope
        scope.is_a?(ConstRead) && FLOAT_CONSTANTS.fetch(scope.name, []).include?(node.name)
      end

      # `body` is the unit's tree.
      #: (Hir::node? body) -> void
      def initialize(body)
        @accessors = {}
        @methods = {}
        @numeric = {}
        @floats = false
        read(body, false)
      end

      # What a call of `name` finds in the unit: `:accessor` (an
      # `attr_reader`'s method, a struct member's), or `:def`. Nil when the
      # unit defines no such name, or defines it both ways.
      #: (Symbol name) -> Symbol?
      def callee(name)
        return (:def unless @accessors.key?(name)) if @methods.key?(name)

        :accessor if @accessors.key?(name)
      end

      # Whether the unit defines a method of this name.
      #: (Symbol name) -> bool
      def known?(name) = @methods.key?(name) || @accessors.key?(name)

      # Whether `node` makes a class with members: `Struct.new(:x)` or
      # `Data.define(:x)`.
      #: (Send node) -> bool
      def members?(node) = !members(node.recv, node.name).nil?

      # Whether the unit's code makes a Float itself: a literal, a constant
      # or a call of the core's that always gives one.
      #: () -> bool
      def floats? = @floats

      # Whether the unit defines `name` in a class of Integer's.
      #: (Symbol name) -> bool
      def numeric?(name) = @numeric.key?(name)

      private

      # Reads the tree `node`. `numeric` tells that its defs are methods of
      # Integers too.
      #: (untyped node, bool numeric) -> void
      def read(node, numeric)
        case node
        when Def
          @methods[node.name] = true
          @numeric[node.name] = true if numeric
        when ClassDef, ModuleDef then numeric = NUMERIC.include?(node.name)
        when SingletonClassDef then numeric = false
        when Literal then @floats ||= node.value.is_a?(Float)
        when ConstRead then @floats ||= Hints.float_constant?(node)
        when Send
          accessors(node)
          @floats ||= FLOATS.include?(node.name) || (node.name == :rand && node.args.empty?)
          return read(node.block, NUMERIC.include?(refined(node))) if node.name == :refine && node.block
        end
        Hir.each_child(node) { |child| read(child, numeric) }
      end

      # The name of the class that `refine Name do` names, or nil.
      #: (Send node) -> Symbol?
      def refined(node)
        klass = node.args[0]
        klass.name if klass.is_a?(ConstRead)
      end

      # Notes the accessors that the call `node` defines.
      #: (Send node) -> void
      def accessors(node)
        endings = ACCESSORS[node.name]
        endings = members(node.recv, node.name) if endings.nil? && node.recv
        endings&.each do |ending|
          node.args.each { |a| @accessors[:"#{a.value}#{ending}"] = true if a.is_a?(Literal) && a.value.is_a?(Symbol) }
        end
      end

      # What `Struct.new` or `Data.define` adds to each member's name, or nil
      # for another call.
      #: (untyped recv, Symbol name) -> Array[String]?
      def members(recv, name)
        return unless recv.is_a?(ConstRead)

        if recv.name == :Struct && name == :new then ["", "="]
        elsif recv.name == :Data && name == :define then [""]
        end
      end
    end
  end
end
