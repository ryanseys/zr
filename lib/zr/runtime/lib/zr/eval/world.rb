# frozen_string_literal: true

# The part of the tree-walking interpreter that only the runtime can supply.
#
# A program on wasm cannot write machine code while it runs: a module's
# code is fixed when the engine instantiates it, and WASI gives a guest
# no way to load a second module. So a program there includes only the
# front end and walks the tree it builds (lib/zr/eval/interpreter.rb).
# What a node of the tree does, the kernel does as for compiled code: a
# call, a constant, a class variable or a conversion. Those calls are here.

module Zr
  class Eval
    # The kernel's work for walked code (lib/zr/runtime/kernel/eval_walk.rb).
    # A method that can call the program, or raise, takes `ctx`, the context
    # of the node (Tree::Ctx), and `line`, its line. Its work runs under a
    # frame of both, as that of compiled code runs in the frame of its
    # method: a backtrace, a warning and the caller's `$~`, block and
    # locals are those of the walked code. Each method returns the value
    # that compiled code gets.
    module World
      module_function

      # The lexical scope of the calling frame (the caller's, because
      # this method's own frame is on top). A block that the walk made
      # reads it to see whether `class_eval` or `instance_exec` gave it
      # a scope other than the one where it was written.
      def cref = Primitive.zr_eval_cref

      # Two crefs, or any two Values, as the same object. A cref accepts
      # no message, so it cannot be compared by a method call on it.
      def same?(a, b) = Primitive.zr_same_p(a, b)

      # The address of the compiled toplevel of the program's file at
      # `path`, as an Integer, or nil.
      def unit_for(path) = Primitive.zr_unit_for(path)

      # A lexical scope for a class or module body, which a `def` in it
      # defines into and a constant in it is read under.
      def cref_push(mod, outer) = Primitive.zr_cref_push(mod, outer)
      # The module a cref names, and the innermost cref that is a
      # lexical scope rather than an eval's.
      def cref_klass(cref) = Primitive.zr_cref_klass(cref)
      def cref_lexical(cref) = Primitive.zr_cref_lexical(cref)
      # The cref of a walked block that an exec runs (`here`), over the
      # block's own (`outer`) in place of the walker's.
      def walk_cref(here, outer) = Primitive.zr_walk_cref_m(here, outer)

      # A FrameMeta for a scope of the string, as an Integer: `kind` is a
      # key of KINDS, and `names` the table of its locals (env_table).
      KINDS = { def: 1, class: 3, module: 4, block: 5, sclass: 6, top: 8, eval: 9, compiled: 10 }.freeze

      # @rbs kind: Symbol
      # @rbs name: Symbol?
      # @rbs owner: Module?
      # @rbs parent: Integer?
      # @rbs params: Array[Array[Symbol]]?
      # @rbs names: untyped
      # @rbs file: String
      # @rbs evaled: bool
      # @rbs box: untyped
      # @rbs return: Integer
      def walk_meta(kind, name, owner, parent, params, names, file:, evaled:, box: nil)
        Primitive.zr_walk_meta_m([KINDS.fetch(kind), name, owner, file, parent, evaled, box, params, names])
      end

      # The meta of a rescue clause whose `begin` is at `line`, in the
      # scope of `meta`.
      def rescue_meta(meta, line) = Primitive.zr_walk_rescue_meta_m(meta, line)

      # Runs the interpreter's own block, which raises an error of the
      # walked code.
      #: (untyped ctx, Integer line) { () -> bot } -> bot
      def under(ctx, line, &block) = Primitive.zr_walk_under_m(ctx, line, block)

      # A call: a private call goes as one with no receiver, any other as
      # one with a receiver, so a protected method sees the walked self. A
      # bare identifier (`vcall`) that finds no method raises NameError,
      # with the locals of the walked scope.
      # `new` is true for a `new` that ruby compiles to opt_new, `core` for
      # a send that the build made, which the core's own method answers (the
      # kernel's SEND_CORE and SEND_INTERNAL), and `internal` for a send of
      # the runtime's own Ruby, which finds the core's helpers
      # (SEND_INTERNAL).
      # @rbs ctx: untyped
      # @rbs line: Integer
      # @rbs recv: untyped
      # @rbs name: Symbol
      # @rbs args: Array[untyped]
      # @rbs kwargs: Hash[Symbol, untyped]?
      # @rbs blk: Proc?
      # @rbs private: bool
      # @rbs vcall: bool
      # @rbs core: bool
      # @rbs internal: bool
      # @rbs new: bool
      # @rbs return: untyped
      def walk_send(ctx, line, recv, name, args, kwargs:, blk:, private:, vcall: false, core: false, internal: false, new: false)
        mode = if core then 8
               elsif vcall then 1
               elsif private then 0
               else 2
               end
        mode += 64 if core || internal
        mode += 512 if new
        return Primitive.zr_walk_send_m(ctx, line, recv, name, args, blk, mode) unless kwargs

        Primitive.zr_walk_send_m(ctx, line, recv, name, [*args, kwargs], blk, mode + 256)
      end

      # A `yield` to the block of `ctx`.
      #: (untyped ctx, Integer line, Array[untyped] args, Hash[Symbol, untyped]? kwargs) -> untyped
      def walk_yield(ctx, line, args, kwargs)
        return Primitive.zr_walk_yield_m(ctx, line, args, false) unless kwargs

        Primitive.zr_walk_yield_m(ctx, line, [*args, kwargs], true)
      end

      # `super(*args)`. `bare` marks a bare `super` in a block
      # (Hir::Super#in_block).
      #: (untyped ctx, Integer line, Array[untyped] args, kwargs: Hash[Symbol, untyped]?, blk: Proc?, bare: bool) -> untyped
      def walk_super(ctx, line, args, kwargs:, blk:, bare:)
        return Primitive.zr_walk_super_m(ctx, line, args, blk, false, bare) unless kwargs

        Primitive.zr_walk_super_m(ctx, line, [*args, kwargs], blk, true, bare)
      end

      # A bare `super` outside a def, which raises, and `defined?(super)`.
      def bare_super(ctx, line) = Primitive.zr_walk_zsuper_m(ctx, line)
      def super_defined?(ctx, line) = Primitive.zr_walk_super_defined_m(ctx, line)

      # `return value` in a scope that is in no method and no lambda of the
      # walked code.
      #: (untyped ctx, Integer line, untyped value) -> bot
      def walk_return(ctx, line, value) = Primitive.zr_walk_return_m(ctx, line, value)

      # Runs the block, which `leave` can end with a value (Tree#landing).
      #: [T] (untyped place) { () -> T } -> T
      def run_place(place, &block) = Primitive.zr_catch(place, block)
      # Ends the innermost `run_place` of `place` with `value`: each ensure on
      # the way runs. When none runs in this thread or fiber, the `kind`
      # tells the error: ruby's LocalJumpError for a :break or a :return.
      #: (untyped ctx, Integer line, untyped place, untyped value, Symbol kind) -> bot
      def leave(ctx, line, place, value, kind) = Primitive.zr_walk_leave_m(ctx, line, place, value, kind)

      # The `class` and `module` keywords: open the constant, or define
      # it, which records the walked file and line.
      # @rbs (untyped ctx, Integer line, Module base, Symbol name, untyped sup, bool given, bool scoped) -> Class
      def class_define(ctx, line, base, name, sup, given, scoped) = Primitive.zr_walk_class_define_m(ctx, line, base, name, sup, given, scoped)
      def module_define(ctx, line, base, name, scoped) = Primitive.zr_walk_module_define_m(ctx, line, base, name, scoped)
      # The singleton class of `obj`, for `def obj.name`, and with `shown`
      # for `class << obj`.
      def singleton_of(ctx, line, obj, shown) = Primitive.zr_walk_singleton_m(ctx, line, obj, shown)
      # The class that a `def` changes. Under `1.instance_eval` there is
      # none, and it raises TypeError.
      def definee(ctx, line) = Primitive.zr_walk_definee_m(ctx, line)
      # A `def` in `owner`. The Proc `body` runs the method. A def with a
      # receiver (`single`) is public. Another one has the visibility of the
      # code around it, and the singleton copy that `module_function` there
      # makes. `cover` is its site for Coverage.
      # @rbs (untyped ctx, Integer line, Module owner, Symbol name, Proc body, bool single, Integer? cover) -> untyped
      def method_define(ctx, line, owner, name, body, single, cover)
        Primitive.zr_walk_method_define_m(ctx, line, owner, name, body, single, cover)
      end

      # `undef name`, and `alias new_name old_name`.
      def method_undef(ctx, line, name) = Primitive.zr_walk_undef_m(ctx, line, name)
      def method_alias(ctx, line, new_name, old_name) = Primitive.zr_walk_alias_m(ctx, line, new_name, old_name)
      # Whether a call of `name` reaches a method (`defined?`). `explicit`
      # is true for one with a receiver.
      def method_defined?(ctx, line, recv, name, explicit) = Primitive.zr_walk_method_defined_m(ctx, line, recv, name, explicit)

      # A bare constant, `scope::Name`, and a write in `klass`.
      def const_get(ctx, line, name) = Primitive.zr_walk_const_get_m(ctx, line, name)
      def const_defined?(ctx, line, name) = Primitive.zr_walk_const_defined_m(ctx, line, name)
      def const_get_at(ctx, line, scope, name) = Primitive.zr_walk_const_get_at_m(ctx, line, scope, name)
      def const_defined_at?(ctx, line, scope, name) = Primitive.zr_walk_const_defined_at_m(ctx, line, scope, name)
      def const_set(ctx, line, klass, name, value) = Primitive.zr_walk_const_set_m(ctx, line, klass, name, value)
      # The core's own class or module `name`, even when the program
      # replaced the constant.
      #: (Symbol name) -> untyped
      def core(name) = Primitive.zr_walk_core_m(name)

      def cvar_get(ctx, line, name) = Primitive.zr_walk_cvar_get_m(ctx, line, name)
      def cvar_defined?(ctx, line, name) = Primitive.zr_walk_cvar_defined_m(ctx, line, name)
      def cvar_set(ctx, line, name, value) = Primitive.zr_walk_cvar_set_m(ctx, line, name, value)

      # The instance variables of the self of `ctx`.
      def ivar_get(ctx, line, name) = Primitive.zr_walk_ivar_get_m(ctx, line, name)
      def ivar_set(ctx, line, name, value) = Primitive.zr_walk_ivar_set_m(ctx, line, name, value)
      def ivar_defined?(obj, name) = Primitive.zr_walk_ivar_defined_m(obj, name)

      # The globals but `$!`, `$~` and `$_`, and a write of `$~` too.
      # `shown` is the name that the program wrote.
      def gvar_get(ctx, line, name) = Primitive.zr_walk_gvar_get_m(ctx, line, name)
      def gvar_defined?(ctx, line, name) = Primitive.zr_walk_gvar_defined_m(ctx, line, name)
      def gvar_set(ctx, line, shown, name, value) = Primitive.zr_walk_gvar_set_m(ctx, line, shown, name, value)
      def gvar_alias(ctx, line, new_name, old_name) = Primitive.zr_walk_gvar_alias_m(ctx, line, new_name, old_name)
      # The global that `$name` aliases, from the record of an `alias` that
      # ran, or nil (Runtime#alias_of).
      def alias_of(name) = Primitive.zr_gvar_get_m(Hir::Build.alias_record(name))
      # `$!`, which no global table holds.
      #: () -> Exception?
      def errinfo = Primitive.zr_gvar_errinfo
      # `$~` of the code whose `$~` and `$_` are in `svars` (Ctx#svars). The
      # runtime writes over a match that no program has read, so only this
      # reads it.
      #: ([MatchData?, String?] svars) -> MatchData?
      def last_match(svars) = Primitive.zr_walk_last_match_m(svars)
      # A part of that match (Hir::BackRef), or nil with no match: `kind` is
      # :nth, with the group's number, :pre, :post or :last.
      #: (untyped ctx, Integer line, Symbol kind, Integer? number) -> String?
      def backref(ctx, line, kind, number) = Primitive.zr_walk_backref_m(ctx, line, kind, number)

      # The elements of `*value`; the values of `a, b = value`, or of one
      # that a block's or a def's `(a, b)` takes apart; the block of a call
      # with `&value`; and the String of `"#{part}..."`. A BasicObject is a
      # value too.
      #: (untyped ctx, Integer line, untyped value) -> Array[untyped]
      def splat(ctx, line, value) = Primitive.zr_walk_splat_m(ctx, line, value)
      #: (untyped ctx, Integer line, untyped value) -> Array[untyped]
      def values(ctx, line, value) = Primitive.zr_walk_values_m(ctx, line, value)
      #: (untyped ctx, Integer line, untyped value) -> Proc?
      def block_pass(ctx, line, value) = Primitive.zr_walk_block_pass_m(ctx, line, value)
      # Each part is a String, or what interp_text gives for a `#{value}`.
      #: (untyped ctx, Integer line, Array[untyped] parts) -> String
      def interp(ctx, line, parts) = Primitive.zr_walk_interp_m(ctx, line, parts)
      #: (untyped ctx, Integer line, untyped value) -> untyped
      def interp_text(ctx, line, value) = Primitive.zr_walk_interp_text_m(ctx, line, value)
      # A Hash literal: the keys and values of `pairs`, and `**value`.
      #: (untyped ctx, Integer line, Hash[untyped, untyped] hash, Array[untyped] pairs) -> Hash[untyped, untyped]
      def hash_store(ctx, line, hash, pairs) = Primitive.zr_walk_hash_store_m(ctx, line, hash, pairs)
      #: (untyped ctx, Integer line, Hash[untyped, untyped] hash, untyped value) -> Hash[untyped, untyped]
      def hash_update(ctx, line, hash, value) = Primitive.zr_walk_hash_update_m(ctx, line, hash, value)
      # `low..high`, or `low...high`.
      #: (untyped ctx, Integer line, untyped low, untyped high, bool exclusive) -> Range[untyped]
      def range(ctx, line, low, high, exclusive) = Primitive.zr_walk_range_m(ctx, line, low, high, exclusive)
      # Whether a rescue clause for `klass` catches `error`.
      #: (untyped ctx, Integer line, Exception error, untyped klass) -> untyped
      def catches?(ctx, line, error, klass) = Primitive.zr_walk_exc_match_m(ctx, line, error, klass)

      # Raises SystemStackError when ruby's VM stack would not hold the
      # receiver and `n` arguments, as a compiled call checks.
      def vm_stack_args(ctx, line, n) = Primitive.zr_walk_vm_stack_m(ctx, line, n)
      # Raises the LoadError of a feature that zr has no file for.
      def unloadable(ctx, line, what) = Primitive.zr_walk_unloadable_m(ctx, line, what)

      # While the walk runs, the caller of the runtime is the program,
      # not the interpreter's own file, which loaded hidden from the
      # program. So a constant that the string defines is the program's,
      # and so is a require that it makes. `box` is the Ruby::Box of the
      # walked code, or nil for main: the box that these World calls read
      # and write in. walk_enter returns the box of the walk around it,
      # which walk_leave puts back.
      #: (untyped box) -> untyped
      def walk_enter(box) = Primitive.zr_walk_enter(box)
      #: (untyped outer) -> void
      def walk_leave(outer) = Primitive.zr_walk_leave(outer)
      # The box of the walk that runs now, or nil.
      def walk_box = Primitive.zr_walk_box

      # `proc`, a block of the interpreter that runs walked code, with the
      # self of that code and its record (Tree::Walked), which the runtime
      # asks for what a compiled Proc's own code and scope tell.
      #: (Proc proc, untyped self_, untyped walked) -> Proc
      def walk_proc(proc, self_, walked) = Primitive.zr_walk_proc_m(proc, self_, walked)
      # Whether the calling block runs as a lambda or as a method's body.
      #: () -> bool
      def lambda? = Primitive.zr_walk_lambda_p

      # The locals of one scope, as the kernel keeps those of compiled code
      # that an eval or a Binding reads: an Env, whose slots have names. It
      # accepts no message, as a cref. env_table makes the table of a scope's
      # names, env a new Env inside another one (nil for none), and the rest
      # read and write it.
      #: (Array[Symbol] names) -> untyped
      def env_table(names) = Eval.walk_tables[names] ||= Primitive.zr_walk_env_table_m(names)
      def env(outer, table) = Primitive.zr_walk_env_m(outer, table)
      def env_get(env, index) = Primitive.zr_walk_env_get_m(env, index)
      def env_set(env, index, value) = Primitive.zr_walk_env_set_m(env, index, value)
      #: (untyped env) -> Array[Symbol?]
      def env_names(env) = Primitive.zr_walk_env_names_m(env)
      def env_outer(env) = Primitive.zr_walk_env_outer_m(env)

      # The Binding of the walked code of `ctx`.
      #: (untyped ctx, Integer line) -> Binding
      def walk_binding(ctx, line) = Primitive.zr_walk_binding_m(ctx, line)
      # The context of the walked code that `b` is the Binding of, or nil.
      #: (Binding b) -> untyped
      def binding_walked(b) = Primitive.zr_walked(b)
      # The names of the scopes of a Binding, innermost first; its innermost
      # Env, or nil; the FrameMeta, the parameters, the block and the
      # `[$~, $_]` cell of its code.
      #: (Binding b) -> Array[Array[Symbol?]]
      def binding_scopes(b) = Primitive.zr_binding_scopes(b)
      def binding_env(b) = Primitive.zr_walk_binding_env_m(b)
      def binding_env_set(b, env) = Primitive.zr_walk_binding_env_set_m(b, env)
      def binding_meta(b) = Primitive.zr_walk_binding_meta_m(b)
      def binding_parameters(b) = Primitive.zr_binding_parameters(b)
      def binding_block(b) = Primitive.zr_binding_block_m(b)
      def binding_svars(b) = Primitive.zr_binding_svars(b)

      # Coverage's counters, for the line events and branch counters of
      # walked code (`Hir::Trace`, `Hir::Cover`).
      # The index of the Coverage row of a walk of `path`, or nil before
      # Coverage is set up; then one run of a line in that row.
      def coverage_begin(path, loaded) = Primitive.zr_coverage_begin_m(path, loaded)
      def coverage_line(row, line, jump) = Primitive.zr_coverage_line_at_m(row, line, jump)
      def coverage_branch(id) = Primitive.zr_coverage_branch_m(id)
      # Whether a TracePoint can hear walked code: one is enabled, or the
      # program was built with trace events (Runtime#tracing?).
      def tracing? = Primitive.zr_trace_armed_m || Primitive.zr_trace_built_m
      # Fires the TracePoint event `bit` (a RUBY_EVENT_ bit, with
      # TRACE_LAMBDA for a lambda's block events), as compiled code fires
      # it; `value` is a closing event's. Returns `value`.
      def walk_trace(ctx, line, bit, value) = Primitive.zr_walk_trace_m(ctx, line, bit, value)

      # A String literal's chill.
      def chill(string) = Primitive.zr_str_chill(string)
      # A path from the system, in the locale's encoding (`zr_path_str`).
      def path(string) = Primitive.zr_path_str(string)
      # A frozen String literal of the walked code (Tree#frozen_string):
      # `kind` 0 interns, 1 interns unless String#freeze is redefined, and 2
      # unless String#-@ is.
      def frozen_string(text, kind) = Primitive.zr_walk_frozen_m(text, kind)
      # A frozen copy of `text` that names `file:line`, where it was made,
      # and `string` itself with its place.
      def debug_string(text, file, line) = Primitive.zr_walk_debug_string_m(text, file, line)
      def created_at(string, file, line) = Primitive.zr_walk_created_m(string, file, line)

      # Eval support's own require of a file that the program carries.
      #: (String path) -> bool
      def require_hidden(path) = Primitive.zr_walk_require_hidden_m(path)
    end
  end
end
