# frozen_string_literal: true

module Zr
  class Eval
    # What an eval needs from the program it runs inside: the symbol
    # table that the program was built on, and the program's `using` entries.
    class Runtime
      # A name for each id, nil for a pad (`Machine::Symbols`).
      #: () -> Array[String?]
      def symbol_names = Primitive.zr_symbol_table.map { |sym| sym&.to_s }
      #: () -> Integer
      def sites = Primitive.zr_static_sites
      #: (String name) -> Integer
      def intern(name) = Primitive.zr_intern_id(name)

      # A `using` entry is a position in one table that the whole program
      # shares. All the program's entries are taken before its first line,
      # so a snippet numbers its own entries after them and takes them
      # immediately: nothing runs in between to take them for it.
      #: () -> Integer
      def activations = Primitive.zr_activations_count

      # The old name of `alias $name $&` once that alias has run
      # (Hir::Build.alias_record), or nil.
      #: (Symbol name) -> Symbol?
      def alias_of(name) = Primitive.zr_gvar_get_m(Hir::Build.alias_record(name))

      # An eval compiles its string with TracePoint's events when one is
      # enabled, as ruby's instructions fire them, and always in a program
      # built with them: a TracePoint enabled later sees the eval's code
      # as it sees the program's.
      #: () -> bool
      def tracing? = Primitive.zr_trace_armed_m || Primitive.zr_trace_built_m

      # Whether an eval's code depends on a TracePoint enabled now, so a
      # later eval of the same string compiles again.
      #: () -> bool
      def traced_for_now? = Primitive.zr_trace_armed_m && !Primitive.zr_trace_built_m
      #: (Integer? count) -> void
      def take_activations(count) = Primitive.zr_activations_reserve_m(count)

      # The SHA-256 of each source file of the compiler that this program
      # links in, by path (lib/zr/load_tables.rb).
      #: () -> Hash[String, String]
      def self.sources = Primitive.zr_load_names(8).lines(chomp: true).to_h { |row| row.split("\t", 2) }

      # The library directories the program was built against, as its
      # build named them (Library::Roots.stdlib), or none where it does not
      # eval.
      #: () -> Array[String]
      def self.library_roots = Primitive.zr_load_names(0).split("\n")

      # A warning of the parser about eval'd code, as compiled code gives
      # it (zr_parse_warning): it goes to the program's own `Warning.warn`.
      # One that only a true $VERBOSE prints starts with VERBOSE_WARNING.
      #: (String text) -> void
      def self.parse_warning(text)
        verbose = text.start_with?(Hir::Build::Loader::VERBOSE_WARNING)
        Primitive.zr_parse_warning_m("#{verbose ? text[1..] : text}\n", verbose)
      end

      # Runs the block as ruby runs its parser and its compiler, which are C:
      # no signal's command, no finalizer, no interrupt and no other thread
      # comes in the middle, ObjectSpace does not show the objects that the
      # block makes, and the program's `$;`, `$,` and `$/` do not count
      # there (kernel/backstage.rb). So the block runs no code of the
      # program.
      #: [T] () { () -> T } -> T
      def self.backstage
        was = Primitive.zr_backstage(true)
        begin
          yield
        ensure
          Primitive.zr_backstage(was)
        end
      end

      # A pause between two parts of a long `backstage` block, where what
      # waits for its end gets its turn.
      #: () -> void
      def self.pause = Primitive.zr_backstage_pause
    end
  end
end
