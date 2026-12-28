# frozen_string_literal: true
# shareable_constant_value: literal

# Derived from prism's C (MIT); see THIRD_PARTY_NOTICES.md.

module Prism
  module Ruby
    # pm_scope_t: the locals one scope declares, what its parameters forward,
    # and whether it is closed to the scope around it.
    class Scope
      # pm_scope_parameters_t
      FORWARDING_POSITIONALS = 0x1
      FORWARDING_KEYWORDS = 0x2
      FORWARDING_BLOCK = 0x4
      FORWARDING_ALL = 0x8
      IMPLICIT_DISALLOWED = 0x10
      NUMBERED_INNER = 0x20
      NUMBERED_FOUND = 0x40

      # `locals_start` is where the scope's locals start in Locals, `level`
      # counts scopes from 1, and `floor` is where the first local that the
      # scope can see is.
      attr_reader :previous, :locals_start, :level, :floor, :implicit_parameters
      attr_accessor :parameters, :shareable_constant

      def initialize(previous, closed, locals_start)
        @previous = previous
        @closed = closed
        @locals_start = locals_start
        @level = previous ? previous.level + 1 : 1
        @floor = closed || previous.nil? ? locals_start : previous.floor
        @implicit_parameters = []
        @parameters = 0
        @shareable_constant = previous ? previous.shareable_constant : 0
      end

      def closed? = @closed
    end

    # The parser's locals stack and its bindings: the locals of every open
    # scope in the order they were declared, and the innermost local of each
    # name. Index 0 has no local, so that it means "not bound".
    class Locals
      # pm_local_t
      Local = Struct.new(:name, :start, :end, :reads, :level, :shadowed)

      def initialize
        @stack = [nil]
        @bindings = Hash.new(0)
      end

      def size = @stack.size

      # Whether the scope itself declares the name.
      def declared?(scope, name) = @bindings[name] >= scope.locals_start

      # pm_parser_local_depth_constant_id: how many scopes out the name's
      # local is, or -1.
      def depth(scope, name)
        index = @bindings[name]
        index < scope.floor ? -1 : scope.level - @stack[index].level
      end

      # pm_locals_write
      def write(scope, name, start, finish, reads)
        shadowed = @bindings[name]
        return if shadowed >= scope.locals_start

        @bindings[name] = @stack.size
        @stack << Local.new(name, start, finish, reads, scope.level, shadowed)
      end

      # pm_locals_read
      def read(name) = @stack[@bindings[name]].reads += 1

      # pm_locals_unread
      def unread(name) = @stack[@bindings[name]].reads -= 1

      # pm_locals_reads
      def reads(name) = @stack[@bindings[name]].reads

      # The locals of the scope, which is the innermost one.
      def scope_locals(scope) = @stack[scope.locals_start..]

      # pm_parser_scope_pop's part: the scope's locals no longer bind.
      def pop(scope)
        while @stack.size > scope.locals_start
          local = @stack.pop
          @bindings[local.name] = local.shadowed
        end
      end
    end
  end
end
