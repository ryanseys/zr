# frozen_string_literal: true

require_relative "tree"

module Zr
  class Eval
    class Interpreter < Eval
      # Walks `source` in `scope` (the Binding of the calling frame), with
      # `self_` and `cref`. A `yield` in the string calls the block of that
      # frame. `add` marks a `Binding#eval`: a new local of the
      # string becomes a local of the Binding, as in ruby. `loaded` marks a
      # file that a load or require walks (`walk_next`): Coverage measures
      # it as a file, not as an eval. The parser's warnings come before the
      # walk, unless a compile gave them already (`quiet`). `debug_frozen`
      # builds with debug_frozen_string_literal: each frozen literal knows
      # where it was made. `compiled` code shows the label `<compiled>`.
      # `box` is the Ruby::Box that the code runs in: a box's eval gives
      # it, and an eval in walked code runs in the box of that code.
      #
      # It reads the runtime only through `World`, so the tests run it on
      # CRuby over a `World` of plain Ruby (test/support/interpreter_world.rb).
      # @rbs (untyped source, Binding scope, file: untyped, line: _ToInt, self_: untyped, cref: untyped,
      #        ?add: bool, ?loaded: bool, ?quiet: bool, ?debug_frozen: bool, ?compiled: bool, ?box: untyped) -> untyped
      def self.evaluate(source, scope, file:, line:, self_:, cref:, add: false, loaded: false, quiet: false, debug_frozen: false,
                        compiled: false, box: World.walk_box)
        file = string(file)
        source = string(source)
        # eval_make_iseq: a source that is not ASCII compatible cannot be read.
        raise ArgumentError, "invalid source encoding" unless source.encoding.ascii_compatible?

        hir = built(source, file, line.to_int, scope, loaded, debug_frozen: debug_frozen)
        hir.warnings.each { |text| Runtime.parse_warning(text) } unless quiet
        tree = Tree.new(file, loaded: loaded, box: box)
        outer = held(scope)
        own = tree.open_scope(hir, outer)
        # A new local of a Binding#eval becomes one of the Binding.
        World.binding_env_set(scope, own.env) if add && !hir.locals.empty?
        # An eval's code shows the label of the code that calls it, or that
        # its Binding is of; a required file's is `<top (required)>`.
        meta = if compiled then tree.scope_meta(hir, :compiled, nil, nil, nil)
               elsif loaded then tree.scope_meta(hir, :top, nil, nil, nil)
               else tree.scope_meta(hir, :eval, nil, nil, World.binding_meta(scope))
               end
        # The context of the code around the string, when that is walked
        # code too: an eval in a string, or a Binding made in one. A `return`
        # and a `$~` of the new string are those of that code.
        around = World.binding_walked(scope) #: Tree::Ctx?
        ctx = Tree::Ctx.new(self_: self_, cref: cref, chain: [own, *outer], block: World.binding_block(scope),
                            svars: around ? around.svars : World.binding_svars(scope), meta: meta,
                            home: around&.home, site: nil, turn: nil, start: nil)
        outer_box = World.walk_enter(box)
        begin
          tree.run(hir, ctx, file: loaded || compiled)
        ensure
          World.walk_leave(outer_box)
        end
      rescue Hir::Invalid => e
        warned(e) unless quiet
        raise syntax_error(e.message)
      rescue SyntaxError => e
        warned(e) unless quiet
        e.set_backtrace(caller_locations(0)) unless e.backtrace == [e.path]
        raise e
      end

      # Gives the parser's warnings that came before the syntax error
      # `error`, as the eval compiler does (Compiler#warned).
      #: (Exception error) -> void
      def self.warned(error)
        return unless error.instance_variable_defined?(:@zr_warnings)

        warnings = error.remove_instance_variable(:@zr_warnings) #: Array[String]
        warnings.each { |text| Runtime.parse_warning(text) }
      end

      # Builds the tree one scope inside the scopes of the frame, as the
      # eval compiler does. A write to a name that the frame has goes to the
      # frame. A new name stays in the scope of the string. Under Coverage's
      # `eval: true`, the tree gets its line events and branch counters
      # after those already in use, as a compiled eval's does. A `loaded`
      # file gets them whenever Coverage measures, as a compiled file does
      # (Compiler#compiled_file).
      #
      # A string that runs again in a scope of the same shape walks the
      # tree of its first build, as the eval compiler runs the code of its
      # first compile (a loop of `eval("")`). Under Coverage each build
      # takes counters of its own, so none is kept.
      #: (String source, String file, Integer line, Binding scope, bool loaded, ?debug_frozen: bool) -> Hir::Program
      def self.built(source, file, line, scope, loaded, debug_frozen: false)
        # Hir only tests a name for membership, so a slot with no name
        # matches nothing.
        names = World.binding_scopes(scope) #: Array[Array[Symbol]]
        params = World.binding_parameters(scope)
        return kept_tree(source, file, line, names, params, loaded: loaded, debug_frozen: debug_frozen) if Ractor.main?

        # The parse reads the main Ractor's tables (RbConfig, prism's), so
        # another Ractor's tree is built there, as the compiler compiles
        # there (Eval::OnMain).
        Ractor.__send__(:on_main) { kept_tree(source, file, line, names, params, loaded: loaded, debug_frozen: debug_frozen) }
      end

      # The tree of `source`, the one built before for the same string and
      # scope shape when there is one, and when each global alias that its
      # build asked about is as it was. A string that did not parse raises
      # a copy of its first error, as the eval compiler does: a loop that
      # evals a broken string parses it once.
      # @rbs source: String
      # @rbs file: String
      # @rbs line: Integer
      # @rbs names: Array[Array[Symbol]]
      # @rbs params: untyped
      # @rbs loaded: bool
      # @rbs debug_frozen: bool
      # @rbs return: Hir::Program
      def self.kept_tree(source, file, line, names, params, loaded:, debug_frozen: false)
        coverage = covering
        traced = World.tracing?
        key = [-source, source.encoding, -file, line, names, params, loaded, debug_frozen, traced] if coverage.nil?
        trees = Eval.walk_trees
        if key && (kept = trees[key])
          raise kept.dup if kept.is_a?(Exception)

          hir, asked = kept
          return hir if asked.all? { |name, value| World.alias_of(name) == value }
        end

        asked = {} #: Hash[Symbol, Symbol?]
        begin
          hir = built_new(source, file, line, names, params, coverage: coverage, loaded: loaded, asked: asked,
                                                             debug_frozen: debug_frozen, traced: traced)
        rescue Hir::Invalid, SyntaxError => e
          keep_tree(trees, key, e.dup) if key
          raise
        end
        keep_tree(trees, key, [hir, asked]) if key
        hir
      end

      # Keeps a tree, or the error of a parse, under `key`.
      #: (Hash[untyped, untyped] trees, untyped key, untyped kept) -> void
      def self.keep_tree(trees, key, kept)
        trees.shift if trees.size >= KEPT_TREES
        trees[key] = kept
      end

      # The trees that `built` keeps, at most: the strings that a program
      # evals in a loop are few.
      KEPT_TREES = 256

      # The build asks for the global that each `$name` aliases (`alias $a
      # $~` that ran), as the eval compiler's does, and `asked` gets the
      # answers.
      # @rbs (String source, String file, Integer line, Array[Array[Symbol]] names, untyped params, coverage: untyped,
      #       loaded: bool, ?asked: Hash[Symbol, Symbol?], ?debug_frozen: bool, ?traced: bool) -> Hir::Program
      def self.built_new(source, file, line, names, params, coverage:, loaded:, asked: {}, debug_frozen: false, traced: false)
        own = [] #: Array[Symbol]
        # The front end joins, splits and reads lines with ruby's defaults,
        # as the eval compiler's does (`Eval.plainly`); the walk itself runs
        # with the program's separators.
        measured = loaded ? !coverage.nil? : coverage&.send(:measures_evals?) || false
        # The tree has its trace events where Coverage measures it, and
        # where a TracePoint can hear them (World.tracing?), as the eval
        # compiler builds with the events (Runtime#tracing?).
        options = BuildOptions.new(trace: measured || traced, switches: Hir::Switches.new(debug_frozen_string_literal: debug_frozen))
        hir = Runtime.plain_separators do
          Hir.build(source, file, options, program: false, line: line, scopes: [*names.reverse, own], method: params,
                                                                  def_base: (coverage.send(:next_def_site) if measured),
                                                                  branch_base: (coverage.send(:next_branch_id) if measured),
                                                                  aliases: ->(old) { asked[old] = World.alias_of(old) })
        end
        if loaded
          coverage&.send(:compiled_lines!, hir.coverable, hir.defs, false, hir.branches)
        elsif coverage
          cover_eval(coverage, hir, source, line)
        end
        hir
      end

      # Parses `source` for a compile whose walk comes later
      # (Interpreter#compile): raises its SyntaxError now, and with
      # `warn_now` gives the parser's warnings now.
      #: (String source, String file, Integer line, bool warn_now) -> void
      def self.check(source, file, line, warn_now)
        hir = Runtime.plain_separators do
          Hir.build(source, file, BuildOptions.new, program: false, line: line, scopes: [[]], aliases: ->(old) { World.alias_of(old) })
        end
        hir.warnings.each { |text| Runtime.parse_warning(text) } if warn_now
      rescue Hir::Invalid, SyntaxError => e
        warned(e) if warn_now
        raise e.is_a?(SyntaxError) ? e.tap { |syntax| syntax.set_backtrace(caller_locations(0)) } : syntax_error(e.message)
      end

      # A SyntaxError whose backtrace starts at the eval call. The walker's
      # own frames show in no backtrace, as ruby's compiler is C.
      #: (String message) -> SyntaxError
      def self.syntax_error(message)
        error = SyntaxError.new(message)
        error.set_backtrace(caller_locations(0))
        error
      end

      # The scopes of the Binding, innermost first, in the order of lookup.
      #: (Binding scope) -> Array[Tree::Scope]
      def self.held(scope)
        out = [] #: Array[Tree::Scope]
        env = World.binding_env(scope)
        while env
          out << Tree::Scope.new(env, Tree::Scope.slots(World.env_names(env)))
          env = World.env_outer(env)
        end
        out
      end

      private_class_method :built, :built_new, :held, :keep_tree, :syntax_error, :warned
    end
  end
end
