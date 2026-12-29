# frozen_string_literal: true
# typed: false

require_relative "../paths"
require_relative "store"

module Zr
  module Cache
    # A file's assembled machine code, kept between builds in the store
    # (lib/zr/cache/store.rb) as kind `unit`.
    #
    # A unit's code does not depend on the compile order. Its names come
    # from its source file, and its symbol ids and literal slots are words
    # that the link fills (`SymbolNumbering.number`). So the same file gives the
    # same bytes in any program, and a build can read them back instead of
    # making them again. This saves most of a large build's time (about
    # four fifths).
    #
    # **The cache fails closed.** The key contains every input of a unit's
    # bytes. zr does not cache a program with numbers that the key cannot
    # contain: a program that measures coverage (a def site's entry comes
    # from a counter that the whole program shares). It is rare, and it
    # would give wrong code without an error.
    #
    # The names of the other units are also an input. A `require` or an
    # `autoload` refers to the entry of the unit it runs
    # (`Zr::Lower#unit_entry`), and to that unit's path as the program
    # shows it. The entry is made from the file path when the path is
    # absolute, else from the unit's position in the program. So the key
    # contains the path and the entry of each unit that this unit's
    # requires and autoloads reach, and no other entry: a `require` added
    # to one file lowers only that file again, not every unit.
    #
    # A `using` takes the next activation entry of the program, and each
    # call under it has that number. So the key of a file with a `using`
    # contains the numbers that it took.
    #
    # So is the build around a file. The switches that apply to every
    # file (`Switches#unit_key`) and what the builder read of the program
    # for the file (`Hir::Unit#context`, such as whether it is the
    # program's own file) shape its HIR: a `require "rubygems"` lowers one
    # way with gems and another without.
    class Unit
      # @rbs @stamp: String
      # @rbs @entries: Array[String]

      # The format of the cache entries. Increase it to make every entry
      # from an older zr a miss.
      VERSION = 5

      # The cache for `program`, or nil if no key can describe this
      # program. `entries` are the program's unit entries, in order, and
      # `switches` are the ruby switches that it was built with.
      #: (Hir::Program program, runtime: String, entries: Array[String], switches: Hir::Switches) -> Unit?
      def self.for(program, runtime:, entries:, switches:)
        return nil if program.coverable&.any?

        new(runtime: runtime, traced: program.traced ? 1 : 0, plain_new: program.plain_new ? 1 : 0, entries: entries,
            switches: switches.unit_key)
      end

      #: (runtime: String, traced: Integer, plain_new: Integer, entries: Array[String], ?switches: String) -> void
      def initialize(runtime:, traced:, plain_new:, entries:, switches: "")
        # `runtime` is the runtime's ABI digest (`RuntimeSources#abi_digest`):
        # the compiler, the kernel's description and the kernel's names. A
        # unit's code has only the kernel's ids and calls the core only by
        # name, so no core edit changes it. `traced` and `plain_new` change
        # the code of every send, and `switches` (`Switches#unit_key`) the
        # HIR of every file.
        @stamp = "#{VERSION}\0#{runtime}\0#{traced}\0#{plain_new}\0#{switches}"
        @entries = entries
      end

      # A digest of every input of the bytes of `unit` under `prefix`, or
      # nil if one input is a number that this key cannot contain. A build
      # takes it once, then takes and keeps the unit by it.
      #: (Hir::Unit unit, String prefix) -> String?
      def key(unit, prefix)
        return nil if unit.source.nil?

        Store.key(@stamp, prefix, unit.file, *Unit.parts(unit) { |reached| entry(reached) })
      end

      # Whether an earlier build left code under `key`.
      #: (String key) -> bool
      def kept?(key) = File.exist?(Store.path(:unit, key))

      # `[functions, data]` an earlier build left under `key`, or nil.
      # (Marshal gives the value, so its type is not checked.)
      #: (String key) -> untyped
      def take(key) = Store.read(:unit, key)

      # Stores the code that this build made under `key`, for the next
      # build. Stores nothing if a source changed during the build
      # (`SourceGuard.check!`).
      #: (String key, Array[Obj::Code | IR::Function] functions, Array[Obj::Datum]? data) -> String?
      def keep(key, functions, data)
        Store.write(:unit, key, [functions, data])
      rescue SystemCallError
        nil
      end

      # The inputs of a unit's bytes after its file: its flags, the facts
      # of the build that shaped it (`context`), its source, the activation
      # entries that it took, and what `reached` gives. The block gives the
      # entry of a unit.
      #: (Hir::Unit unit) { (Hir::entry) -> String } -> Array[Integer | String]
      def self.parts(unit, &)
        source = unit.source or raise ArgumentError, "#{unit.file}: a unit with no source"
        entries = unit.activates ? usings(unit.body) : [] #: Array[Integer]
        [unit.internal ? 1 : 0, unit.hidden ? 1 : 0, *unit.context.to_a, "\0", source, *entries, *reached(unit.body, &)]
      end

      # The activation entry of each `using` in `body`, in the order of the
      # tree. Each other number of an activation in it is one of these.
      #: (untyped body, ?Array[Integer] out) -> Array[Integer]
      def self.usings(body, out = [])
        out << body.id if body.is_a?(Hir::Using)
        Hir.each_child(body) { |child| usings(child, out) }
        out
      end

      # The path and the entry of each unit that a require or an autoload
      # in `body` runs, in the order of the tree. The block gives the entry
      # of a unit; a require that runs no unit adds "-". Lowering::EvalSupport keys its
      # pieces the same way.
      #:(untyped body, ?Array[String] out) { (Hir::entry) -> String } -> Array[String]
      def self.reached(body, out = [], &)
        case body
        when Hir::Require, Hir::Autoload
          out << Paths.shown(body.path.to_s) << (body.unit.nil? ? "-" : yield(body.unit))
        end
        Hir.each_child(body) { |child| reached(child, out, &) }
        out
      end

      private

      # A unit's entry: a String names it already (a unit of eval support).
      #: (Hir::entry unit) -> String
      def entry(unit)
        unit.is_a?(String) ? unit : @entries.fetch(unit)
      end
    end
  end
end
