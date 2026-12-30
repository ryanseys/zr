# frozen_string_literal: true

require_relative "../../eval"
require_relative "../../hir"
require_relative "../../refused"

module Zr
  class Eval
    # The tree-walking back end of eval (`lib/zr/eval/interpreter.rb`).
    class Interpreter < Eval
      # The tree-walking interpreter, for a program that cannot write
      # machine code while it runs.
      #
      # The front end is the same as the compiler's: the same prism port,
      # `Hir.build`, desugaring and name resolution. Only the back end is
      # different. The eval compiler lowers the tree to IR and writes it
      # into the process. This class evaluates the tree node by node. It
      # calls into the program with the usual Ruby calls (`__send__`,
      # `define_method`, `instance_variable_get`), and uses `Eval::World`
      # for the tables that compiled code reads inline.
      #
      # It is much slower than compiled code; wasm requires this. But it
      # must not give a result different from ruby. It refuses a form that
      # it does not support, with a message that gives the form and the line.
      class Tree
        # @rbs @file: String
        # @rbs @coverage_row: Integer?
        # @rbs @plain_new: bool?
        # @rbs @sites: Hash[untyped, untyped]
        # @rbs @jumps: Hash[untyped, Array[Symbol]]
        # @rbs @layouts: Hash[untyped, [untyped, Hash[Symbol, Integer]]]
        # @rbs @keeping: Hash[untyped, bool]
        # @rbs @loaded: bool
        # @rbs @internal: bool
        # @rbs @box: untyped

        # A form that the interpreter does not support yet, with its
        # location. The contract lets zr refuse, but not guess.
        class Refused < ::NotImplementedError
          include Zr::Refusal
        end

        # `return`, `break`, `next`, `redo` and `retry` each end a part of the
        # walked code that runs: a method, a loop, a call with a block, one
        # run of a block, a `begin`. Each part that a jump can end is a
        # place: an object of that one run, which the context holds for the
        # jumps in it. The part runs in a catch for its place (`landing`),
        # and a jump throws to it (World.leave), as compiled code's jumps
        # are unwinds with a home. No jump is an exception, so a `rescue
        # Exception` on the way, in walked code or in a compiled method that
        # got a walked block, does not see it, and `$!` stays as it is.
        #
        # The value that a `redo` and a `retry` throw: run the part again.
        AGAIN = ::Object.new.freeze

        # The locals of one scope, in an Env of the kernel (World.env), as
        # those of compiled code that an eval or a Binding reads. So the
        # string, an eval or a Binding in it, and a Proc of either have the
        # same locals, not copies.
        class Scope
          # @rbs @slots: Hash[Symbol, Integer]
          # @rbs @node: untyped

          attr_reader :env #: untyped

          # The slot of each name of an Env.
          #: (Array[Symbol?] names) -> Hash[Symbol, Integer]
          def self.slots(names)
            slots = {} #: Hash[Symbol, Integer]
            names.each_with_index { |name, i| slots[name] ||= i if name }
            slots
          end

          # `node` is the code that the locals belong to: a block, a def, a
          # class body or the whole string. A scope of the code that called
          # eval has none.
          #: (untyped env, Hash[Symbol, Integer] slots, ?untyped node) -> void
          def initialize(env, slots, node = nil)
            @env = env
            @slots = slots
            @node = node
          end

          #: (Symbol name) -> value
          def get(name)
            slot = @slots[name] or return nil
            World.env_get(@env, slot)
          end

          #: (Symbol name, value value) -> value
          def set(name, value)
            slot = @slots[name] or return value
            World.env_set(@env, slot, value)
          end

          # The binding count of each local (Lower::Function#bindings).
          # Without the code, no local counts as bound twice
          # (Lower::Outer#bindings).
          #: () -> Hash[Symbol, Integer]
          def bindings
            node = @node or return Hash.new(0)

            counts = Hir::Locals.assignments(node.body)
            node.params.names.each { |name| counts[name] += 1 } if node.is_a?(Hir::Block) || node.is_a?(Hir::Def)
            counts
          end
        end

        # The context of a node: its self, the lexical scope for constant
        # lookup, the chain of local scopes (innermost first), the block of
        # the body, its `[$~, $_]` cell, and the FrameMeta of the scope
        # (`scope_meta`). The kernel makes a frame of all these for a call
        # from the code (World), so it finds the method that a `super` goes
        # on from, the caller's `$~` or the scope of an `eval` as it does for
        # compiled code. It reads them by their place here
        # (zr_walk_push in lib/zr/runtime/kernel/eval_walk.rb).
        #
        # The rest are the places of the jumps (`landing`): `home` is the
        # method or the lambda that a `return` ends, and nil when the walked
        # code has none. `site` is the loop, or the call with a block, that a
        # `break` ends. `turn` is the run of a loop's or a block's body that
        # a `next` and a `redo` end, and `start` the `begin` that a `retry`
        # runs again.
        # @rbs skip -- typed in sig/zr/eval/interpreter/tree.rbs
        Ctx = Data.define(:self_, :cref, :chain, :block, :svars, :meta, :home, :site, :turn, :start)

        # The walked code of one Proc: a block, a lambda or the body of a
        # def. The Proc itself runs a block of this file, so its code, its
        # parameters and its locals are the interpreter's. The runtime asks
        # this record for those of the program (World.walk_proc): where the
        # code is, its parameters, the locals that it uses from outside,
        # and its Binding. `ctx` is where a block is written, and nil for a
        # def, which sees no locals. `meta` is the FrameMeta of the code.
        class Walked
          # @rbs @tree: Tree
          # @rbs @node: untyped -- a Hir::Block or a Hir::Def
          # @rbs @ctx: untyped -- a Ctx or nil

          # @rbs @meta: Integer -- the kernel reads it (zr_walked_body_p)

          #: (Tree tree, Hir::Block | Hir::Def node, Ctx? ctx, Integer meta) -> void
          def initialize(tree, node, ctx, meta)
            @tree = tree
            @node = node #: untyped
            @ctx = ctx #: untyped
            @meta = meta
          end

          # Where the code starts and ends, as zr_meta_span gives it for
          # compiled code: [path, whether it comes from a file, line,
          # column, end line, end column, 0], or nil for a block that the
          # build made.
          #: () -> Array[untyped]?
          def span = ([*@tree.source, *@node.span, 0] if @node.span)

          # The path and the line of `source_location`.
          #: () -> [String, Integer]
          def place = [@tree.source.first, @node.span&.first || @node.line]

          # `parameters`. A plain proc (`lenient`) has no required ones.
          #: (bool lenient) -> Array[Array[Symbol]]
          def rows(lenient)
            rows = @node.params.rows
            return rows unless lenient

            rows.map { |row| row.first == :req ? [:opt, *row.drop(1)] : row }
          end

          # `arity`: a lambda's (`strict`) is a method's. A plain proc's is
          # its required count, or -(count + 1) only with a rest.
          #: (bool strict) -> Integer
          def arity(strict)
            params = @node.params
            return params.arity if strict

            min = params.min_args + (params.required_keywords.empty? ? 0 : 1)
            params.rest? ? -min - 1 : min
          end

          #: (Proc proc) -> Proc
          def ruby2_keywords(proc)
            @tree.keep_keywords(@node)
            proc
          end

          # `[name, written, rebound]` for each local that the block uses
          # from outside itself, as Lower::Function#capture_rows gives it.
          #: () -> Array[[Symbol, bool, bool]]
          def capture_rows
            Hir::Locals.captures(@node).map { |name, depth, written| [name, written, outer(depth).bindings[name] > 1] }
          end

          # The value of one of those locals.
          #: (Symbol name) -> value
          def captured(name)
            row = Hir::Locals.captures(@node).find { |local, _, _| local == name } or return nil
            outer(row[1]).get(name)
          end

          #: () -> bool
          def yields? = Hir::Locals.yields?(@node)

          # `Proc#binding`: the scope where the block is written.
          #: () -> Binding
          def scope = World.walk_binding(@ctx.with(meta: @meta), place.last)

          private

          # The scope `depth` levels out from the block.
          #: (Integer depth) -> Scope
          def outer(depth) = @ctx.chain.fetch(depth - 1)
        end

        # `loaded` marks a file that a require walks, which has an absolute
        # path, where an eval's code has none. `box` is the Ruby::Box of the
        # code (nil for main): each walk of it, and each method and block
        # that it defines, runs in that box. A file of the runtime's own
        # libraries is internal: its sends reach the core's helpers, as they
        # do in compiled code (Lower's `send_mode`).
        #: (String file, ?loaded: bool, ?box: untyped) -> void
        def initialize(file, loaded: false, box: nil)
          @file = file
          @loaded = loaded
          @internal = loaded && Library::Roots.internal_library?(file)
          @box = box
          # Tables of the walk, with addresses of the kernel's in them: the
          # program does not find them in ObjectSpace.
          Runtime.backstage do
            @sites = {}.compare_by_identity
            @jumps = {}.compare_by_identity
            @layouts = {}.compare_by_identity
            @keeping = {}.compare_by_identity
          end
        end

        # `ruby2_keywords` of the def or the block `node`, which all Procs of
        # one block share: its rest keeps the keywords of a call as a flagged
        # Hash, which a splat passes on as keywords.
        #: (untyped node) -> void
        def keep_keywords(node) = @keeping[node] = true

        # The FrameMeta of the scope `node` of the walked code, as
        # World.walk_meta gives it, made once for each scope: `kind` and
        # `name` as the compiler gives them, the `owner` of a method, and the
        # meta of the scope around it (for a string, of the code that called
        # eval).
        #: (untyped node, Symbol kind, Symbol? name, Module? owner, Integer? parent) -> Integer
        def scope_meta(node, kind, name, owner, parent)
          params = node.params.rows if node.is_a?(Hir::Def)
          names = layout(node).first
          key = [kind, name, owner, parent, params, names, @file, @loaded, @box]
          metas = Eval.walk_metas
          metas[key] ||= World.walk_meta(kind, name, owner, parent, params, names, file: @file, evaled: !@loaded, box: @box)
        end

        # A new scope for the locals of `node` (a block, a def, a class body
        # or the whole string), inside those of `chain`.
        #: (untyped node, ?Array[Scope] chain) -> Scope
        def open_scope(node, chain = [])
          names, slots = layout(node)
          Scope.new(World.env(chain.first&.env, names), slots, node)
        end

        # The path of the walked code, and whether it is a file (`loaded`).
        #: () -> [String, bool]
        def source = [@file, @loaded]

        # Runs `hir` in `ctx` and returns the value of its body. Code that
        # turns off CRuby's specialized instructions (Hir::Program#plain_new),
        # or that runs after the program turned them off, sends `new`, as
        # the compiled eval does (Eval::Compiler#plain_new?); else `new` is
        # opt_new. A `return` can end a file, or the code of an
        # InstructionSequence (`file`): the place is its scope
        # (zr_walk_return_to).
        #: (Hir::Program hir, Ctx ctx, ?file: bool) -> value
        def run(hir, ctx, file: @loaded)
          @plain_new = hir.plain_new || specialized_off?
          landing(ctx.chain.first, file && jumps_in(hir.body).include?(:return)) { walk(hir.body, ctx) }
        end

        #: () -> bool
        def specialized_off?
          vm = ::RubyVM #: untyped
          vm::InstructionSequence.compile_option[:specialized_instruction] == false
        end

        def walk(node, ctx)
          case node
          when nil then nil
          when Hir::Seq then node.stmts.map { |s| walk(s, ctx) }.last
          when Hir::Literal then literal(node)
          when Hir::PathLiteral then World.path(literal(node.literal))
          when Hir::FrozenString then frozen_string(node)
          when Hir::SelfRef then ctx.self_
          when Hir::Trace then trace(node, ctx)
          when Hir::Cover then World.coverage_branch(node.id)
          when Hir::Send then send_node(node, ctx)
          when Hir::Local then read_local(node, ctx)
          when Hir::Assign then write_local(node, walk(node.value, ctx), ctx)
          when Hir::If then truthy?(walk(node.cond, ctx)) ? walk(node.yes, ctx) : walk(node.no, ctx)
          when Hir::And then and_node(node, ctx)
          when Hir::Or then or_node(node, ctx)
          when Hir::Not then !truthy?(walk(node.value, ctx))
          when Hir::While then while_node(node, ctx)
          when Hir::ArrayLit then node.frozen ? elements(node.elements, node.line, ctx).freeze : elements(node.elements, node.line, ctx)
          when Hir::HashLit then hash_lit(node, ctx)
          when Hir::LiteralSend then walk(node.general, ctx)
          when Hir::KwSplatElement then kwsplat_element(node, ctx)
          when Hir::RangeLit then range(node, ctx)
          when Hir::Interp then World.interp(ctx, node.line, node.parts.map { |part| part.is_a?(Hir::Literal) ? part.value : walk(part, ctx) })
          when Hir::Embedded then embedded(node, ctx)
          when Hir::RegexpLit then regexp(node)
          when Hir::IvarRead then World.ivar_get(ctx, node.line, node.name)
          when Hir::IvarWrite then ivar_write(node, walk(node.value, ctx), ctx)
          when Hir::GvarRead then gvar_read(node, ctx)
          when Hir::GvarWrite then gvar_write(node, walk(node.value, ctx), ctx)
          when Hir::GvarAlias then World.gvar_alias(ctx, node.line, node.new_name, node.old_name)
          when Hir::CvarRead then World.cvar_get(ctx, node.line, node.name)
          when Hir::CvarWrite then World.cvar_set(ctx, node.line, node.name, walk(node.value, ctx))
          when Hir::ConstRead then const_read(node, ctx)
          when Hir::ConstWrite then const_write(node, ctx)
          when Hir::ConstOrWrite then const_or_write(node, ctx)
          when Hir::Def then define(node, ctx)
          when Hir::ClassDef, Hir::ModuleDef then module_def(node, ctx)
          when Hir::SingletonClassDef then singleton_def(node, ctx)
          when Hir::Block then make_proc(node, ctx, lambda: false)
          when Hir::Lambda then make_proc(node.block, ctx, lambda: true)
          when Hir::Begin then begin_node(node, ctx)
          when Hir::Case then case_node(node, ctx)
          when Hir::MultiAssign then multi_assign(node, ctx)
          when Hir::Yield then yield_node(node, ctx)
          when Hir::Super then super_node(node, ctx)
          when Hir::ZSuper then World.bare_super(ctx, node.line)
          when Hir::Return then return_node(node, ctx)
          when Hir::Break then World.leave(ctx, node.line, ctx.site, walk(node.value, ctx), :break)
          when Hir::Next then World.leave(ctx, node.line, ctx.turn, walk(node.value, ctx), :next)
          when Hir::Redo then World.leave(ctx, node.line, ctx.turn, AGAIN, :redo)
          when Hir::RedoPoint then nil
          when Hir::Retry then World.leave(ctx, node.line, ctx.start, AGAIN, :retry)
          when Hir::Defined then defined_node(node, ctx)
          when Hir::IndexOpAssign then index_op_assign(node, ctx)
          when Hir::AttrOpAssign then attr_op_assign(node, ctx)
          when Hir::Alias then alias_node(ctx, node.line, node.new_name, node.old_name)
          when Hir::AliasValue then alias_node(ctx, node.line, walk(node.new_name, ctx), walk(node.old_name, ctx))
          when Hir::Undef then undef_node(ctx, node.line, node.names)
          when Hir::UndefValue then undef_node(ctx, node.line, node.names.map { |n| walk(n, ctx) })
          when Hir::Core then World.core(node.name)
          when Hir::Once then once(node, ctx)
          when Hir::Stop then World.unloadable(ctx, node.line, node.what)
          when Hir::ExtInit then raise ::NotImplementedError, "#{node.path}: a C extension runs only in a binary"
          when Hir::Require then require_node(node, ctx)
          when Hir::Autoload then autoload_node(node, ctx)
          when Hir::BackRef then World.backref(ctx, node.line, node.kind, node.number)
          when Hir::RegexpOnce then site(node) { regexp_once(node.value, ctx) }
          when Hir::Using, Hir::UsingDefaults then refuse(node, "using")
          else refuse(node, node.class.name.split("::").last)
          end
        end

        private

        # The names of the locals of `node`, as World.env_table keeps them,
        # and the slot of each. It reads the node the first time.
        #: (untyped node) -> [untyped, Hash[Symbol, Integer]]
        def layout(node)
          @layouts[node] ||= Runtime.backstage { [World.env_table(node.locals), Scope.slots(node.locals)] }
        end

        # Runs the block, the code of `place`, and returns its value, or that
        # of a jump to the place. A `redo` and a `retry` run the block again.
        # With no such jump in the code (`jumps`), it needs no catch.
        #: [T] (untyped place, bool jumped) { () -> T } -> T
        def landing(place, jumped)
          return yield unless jumped

          value = AGAIN #: untyped
          value = World.run_place(place) { yield } while AGAIN.equal?(value)
          value
        end

        # The jumps that can end a run of the def, the block or the loop
        # `node`, or that a rescue clause of the `begin` `node` has: which of
        # :return, :break, :next (a `redo` too) and :retry. It reads the code
        # the first time.
        #: (Hir::Def | Hir::Block | Hir::While | Hir::Begin node) -> Array[Symbol]
        def jumps(node)
          @jumps[node] ||= jumps_in(case node
                                    when Hir::While then [node.cond, node.body]
                                    when Hir::Begin then node.rescues
                                    else [node.params, node.body]
                                    end)
        end

        # The jumps in the code `node`, without those that end in it: a
        # `next` in a loop, or a `break` in a block. A string that an eval
        # runs can have a `return`, and so can one that a Binding runs.
        #: (untyped node) -> Array[Symbol]
        def jumps_in(node)
          case node
          when Hir::Return then [:return] | jumps_in(node.value)
          when Hir::Send
            found = jumps_in(node.to_a)
            Hir::Locals.open_form?(node) ? [:return] | found : found
          when Hir::Break then [:break] | jumps_in(node.value)
          when Hir::Next then [:next] | jumps_in(node.value)
          when Hir::Redo then [:next]
          when Hir::Retry then [:retry]
          when Hir::While then jumps(node) - %i[break next]
          when Hir::Begin then (jumps(node) - [:retry]) | jumps_in([node.body, node.else_body, node.ensure_body])
          when Hir::Block then jumps(node) & [:return]
          when Hir::SingletonClassDef then jumps_in(node.target) | (jumps_in(node.body) & [:return])
          when Hir::ClassDef then jumps_in([node.scope, node.superclass]) | (jumps_in(node.body) & [:return])
          when Hir::ModuleDef then jumps_in(node.scope) | (jumps_in(node.body) & [:return])
          when Hir::Def then jumps_in(node.receiver)
          when Hir::Lambda then []
          else
            found = [] #: Array[Symbol]
            Hir.each_child(node) { |child| found |= jumps_in(child) }
            found
          end
        end

        # `return`. In a method that the string defines, or in a lambda, it
        # ends that. Elsewhere the runtime finds what it ends, or raises
        # LocalJumpError, as for compiled eval code: the method of the code
        # that called eval, or the file.
        def return_node(node, ctx)
          value = walk(node.value, ctx)
          ctx.home ? World.leave(ctx, node.line, ctx.home, value, :return) : World.walk_return(ctx, node.line, value)
        end

        # A String literal is a new String each time, chilled as a literal
        # of the program is (`# frozen_string_literal` gives a
        # FrozenString node instead).
        def literal(node)
          value = node.value
          return value unless value.is_a?(::String)
          return value.dup unless node.chilled

          chilled = World.chill(value.dup)
          node.chilled == :debug ? World.created_at(chilled, @file, node.line) : chilled
        end

        # The one value of the site `node`, which the block makes the first
        # time that the walk gets there.
        #: [T] (Hir::node node) { () -> T } -> T
        def site(node)
          @sites.fetch(node) { @sites[node] = yield }
        end

        # A frozen String literal, as the compiler gives it: the one
        # interned String of its text (`shared` true, nil and :uminus, with
        # a send of `freeze` or `-@` when the program redefines it), or
        # under debug_frozen_string_literal the site's own String, which
        # knows its file and line (:debug).
        #: (Hir::FrozenString node) -> String
        def frozen_string(node)
          case node.shared
          when :debug then frozen_sites[node] ||= World.debug_string(node.value, @file, node.line)
          else World.frozen_string(node.value, { true => 0, nil => 1, uminus: 2 }.fetch(node.shared))
          end
        end

        # The String of each frozen literal site that has one of its own, for
        # the whole process: each walk makes a new Tree, and two evals of one
        # InstructionSequence walk the same nodes, so they give one String,
        # as the compiled site does.
        FROZEN_SITES = {}.compare_by_identity

        #: () -> Hash[Hir::FrozenString, String]
        def frozen_sites = FROZEN_SITES

        # A Regexp literal is one frozen object for its site, as ruby
        # makes it once when it compiles the string. It is built as the
        # kernel's literal table builds it (Regexp.literal): a flag letter's
        # encoding pins the pattern, and the build already printed its
        # warnings.
        #: (Hir::RegexpLit node) -> Regexp
        def regexp(node)
          site(node) do
            pinned = node.pinned && ::Encoding.list.index(node.pinned)
            ::Regexp.__send__(:literal, node.source, node.options, pinned).freeze
          end
        end

        # The first value of a `/.../o` literal. The build runs its
        # interpolation in a block of its own, through the core's
        # Kernel.post_exe, which the walker calls in place.
        #: (Hir::node value, Ctx ctx) -> Regexp
        def regexp_once(value, ctx)
          block = value.block if value.is_a?(Hir::Send) && value.name == :post_exe && value.recv.is_a?(Hir::Core)
          block.is_a?(Hir::Block) ? make_proc(block, ctx, lambda: false).call : walk(value, ctx)
        end

        # `low..high`. One with Integer or nil literals (`once`) is one
        # object for its site.
        #: (Hir::RangeLit node, Ctx ctx, ?once: bool) -> Range[untyped]
        def range(node, ctx, once: node.static)
          return site(node) { range(node, ctx, once: false) } if once

          low = walk(node.low, ctx)
          World.range(ctx, node.line, low, walk(node.high, ctx), node.exclusive)
        end

        # Only `false` and `nil` are false.
        # `if` sends nothing to the value, which can be a BasicObject.
        def truthy?(value) = value ? true : false

        def refuse(node, what)
          raise Refused, "#{@file}:#{node.line}: #{what} is not walked yet"
        end

        # Locals. The chain is innermost first. The `depth` of a node is the
        # number of scopes out to the scope that contains the name, as the
        # front end resolved it.
        def read_local(node, ctx)
          scope = ctx.chain[node.depth] or return nil
          scope.get(node.name)
        end

        def write_local(node, value, ctx)
          scope = ctx.chain[node.depth] or return value
          scope.set(node.name, value)
          value
        end

        def ivar_write(node, value, ctx)
          World.ivar_set(ctx, node.line, node.name, value)
          value
        end

        # `$~` and `$_` belong to a frame, not to the global table: the
        # frame that called eval, or a method that the string defines. They
        # are in its cell (Ctx#svars), which a core method that matches or
        # reads a line fills.
        def gvar_read(node, ctx)
          case node.name
          when :$~ then World.last_match(ctx.svars)
          when :$_ then ctx.svars[1]
          # The task's raise, which the walker's rescue set, as compiled
          # code reads it.
          when :$! then World.errinfo
          else World.gvar_get(ctx, node.line, node.name)
          end
        end

        def gvar_write(node, value, ctx)
          if node.name == :$_ then ctx.svars[1] = value
          else World.gvar_set(ctx, node.line, node.shown || node.name, node.name, value)
          end
          value
        end

        # `autoload :Name, "feature"`, a call that the build resolves.
        def autoload_node(node, ctx)
          recv = node.recv ? walk(node.recv, ctx) : ctx.self_
          call(ctx, node.line, recv, :autoload, [node.name, node.feature], private: private_call?(node))
        end

        def and_node(node, ctx)
          left = walk(node.left, ctx)
          truthy?(left) ? walk(node.right, ctx) : left
        end

        def or_node(node, ctx)
          left = walk(node.left, ctx)
          truthy?(left) ? left : walk(node.right, ctx)
        end

        # A `while` or `until`. Its value is nil, or the value of a `break`.
        # A `break` and a `next` in the condition are the loop's own too. A
        # `redo` runs the body with no test of the condition.
        def while_node(node, ctx)
          jumps = jumps(node)
          inner = ctx.with(site: ::Object.new, turn: ::Object.new)
          landing(inner.site, jumps.include?(:break)) do
            test = !node.body_first
            running = true
            while running
              landing(inner.turn, jumps.include?(:next)) do
                tested = test
                test = false
                running = !tested || truthy?(walk(node.cond, inner))
                walk(node.body, inner) if running
              end
              test = true
            end
            nil
          end
        end

        # The elements of an array literal, or the positional arguments of a
        # call, which is at `line`. A `*splat` spreads in its position.
        #: (Array[Hir::node] nodes, Integer line, Ctx ctx) -> Array[value]
        def elements(nodes, line, ctx)
          out = [] #: Array[value]
          nodes.each do |n|
            if n.is_a?(Hir::Splat) then out.concat(World.splat(ctx, line, walk(n.value, ctx)))
            else
              out << walk(n, ctx)
            end
          end
          out
        end

        # The most values that run before their pairs go into a Hash, whose
        # keys' own `hash` runs then (`Lower::Literals`).
        PART = 256

        # `{k => v, **h}`: the pairs are flat, key then value, and a double
        # splat is a key with a nil value. The pairs up to the next double
        # splat, or PART values, run before the first of them is stored. (An
        # `each_slice` calls `each`, whose frame a backtrace shows.)
        #: (Hir::HashLit node, Ctx ctx, ?Integer line) -> Hash[value, value]
        def hash_lit(node, ctx, line = node.line)
          out = {} #: Hash[value, value]
          held = [] #: Array[value]
          at = 0
          while at < node.pairs.size
            key = node.pairs[at]
            if key.is_a?(Hir::HashSplat)
              held = held_pairs(line, held, out, ctx)
              World.hash_update(ctx, line, out, walk(key.value, ctx))
            else
              held << walk(key, ctx) << walk(node.pairs[at + 1], ctx)
              held = held_pairs(line, held, out, ctx) if held.size == PART
            end
            at += 2
          end
          held_pairs(line, held, out, ctx)
          node.frozen ? out.freeze : out
        end

        # Stores the pairs `held` in `out`, and returns the Array for the
        # next ones.
        #: (Integer line, Array[value] held, Hash[value, value] out, Ctx ctx) -> Array[value]
        def held_pairs(line, held, out, ctx)
          World.hash_store(ctx, line, out, held) unless held.empty?
          []
        end

        # `[**h]`: the pairs as one Array element, or no element when the
        # hash is empty.
        def kwsplat_element(node, ctx)
          h = hash_lit(node.pairs, ctx)
          h.empty? ? [] : [h]
        end

        # The text of `#{value}`.
        #: (Hir::Embedded node, Ctx ctx) -> value
        def embedded(node, ctx)
          refuse(node, "a call under a refinement") if node.using
          World.interp_text(ctx, node.line, walk(node.value, ctx))
        end

        # Constants. The lookup is the kernel's, so a name in the string
        # finds the same constant as compiled code in the same scope.
        def const_read(node, ctx)
          return World.const_get_at(ctx, node.line, ::Object, node.name) if node.scope == :top

          if node.scope
            scope = walk(node.scope, ctx)
            # Hir::ConstRead#nil_lexical: a nil scope reads lexically.
            return World.const_get_at(ctx, node.line, scope, node.name) unless nil.equal?(scope) && node.nil_lexical
          end
          World.const_get(ctx, node.line, node.name)
        end

        # The scope runs before the value.
        def const_write(node, ctx)
          base = const_base(node, ctx)
          const_store(node, base, walk(node.value, ctx), ctx)
        end

        def const_store(node, base, value, ctx)
          World.const_set(ctx, node.line, base, node.name, value)
          value
        end

        # `Name ||= value`: the constant if it is set and truthy.
        def const_or_write(node, ctx)
          scoped = !node.scope.nil?
          base = const_base(node, ctx) if scoped
          set = scoped ? World.const_defined_at?(ctx, node.line, base, node.name) : World.const_defined?(ctx, node.line, node.name)
          if truthy?(set)
            current = scoped ? World.const_get_at(ctx, node.line, base, node.name) : World.const_get(ctx, node.line, node.name)
            return current if truthy?(current)
          end
          const_store(node, scoped ? base : const_base(node, ctx), walk(node.value, ctx), ctx)
        end

        # The scope of a constant write: the scope before `::`, else the
        # innermost lexical scope. The cref of the eval itself is not a
        # lexical scope.
        def const_base(node, ctx)
          return ::Object if node.scope == :top
          return walk(node.scope, ctx) if node.scope

          World.cref_klass(World.cref_lexical(ctx.cref))
        end

        # A call with more arguments than this checks that ruby's VM stack
        # would hold them, as a compiled call does (Lower's MANY_ARGS).
        MANY_ARGS = 1_024

        def send_node(node, ctx)
          refuse(node, "a call under a refinement") if node.using
          send_to(node, node.recv ? walk(node.recv, ctx) : ctx.self_, ctx)
        end

        # The call `node` to the value `recv` of its receiver.
        #: (Hir::Send node, value recv, Ctx ctx) -> value
        def send_to(node, recv, ctx)
          cover_safe(node, recv) if node.covers
          return nil if node.safe && nil.equal?(recv)

          World.vm_stack_args(ctx, node.line, node.args.size) if node.args.size > MANY_ARGS
          args = elements(node.args, node.line, ctx)
          kwargs = keywords(node, args, ctx)
          named = kernel_send?(node)
          name = named ? args.shift : node.name
          private = named ? node.name != :public_send : private_call?(node)
          with_block(node.block, node.line, ctx) do |block|
            call(ctx, node.line, recv, name, args, kwargs, block, private: private, vcall: node.vcall, core: built_send?(node))
          end
        end

        # Whether `node` is a `recv.send(:name, ...)` of the runtime's own
        # Ruby, which calls `name` itself (Lower's `kernel_send`).
        #: (Hir::Send node) -> bool
        def kernel_send?(node)
          return false unless @internal && %i[send __send__ public_send].include?(node.name)

          first = node.args.first
          first.is_a?(Hir::Literal) && Symbol === first.value && !%i[send __send__ public_send].include?(first.value)
        end

        # The keywords of the call `node`, or nil for none: those written in
        # it, or the flagged Hash at the end of a splat, which leaves `args`.
        # The call itself converts a lone `**value`, so an error of that names
        # its line.
        #: (Hir::Send | Hir::Super | Hir::Yield node, Array[value] args, Ctx ctx) -> Hash[value, value]?
        def keywords(node, args, ctx)
          written = node.kwargs or return (kept_keywords(args) if node.args.last.is_a?(Hir::Splat))
          lone = written.pairs.size == 2 && written.pairs.first.is_a?(Hir::HashSplat)
          kwargs = hash_lit(written, ctx, lone ? node.line : written.line)
          kwargs unless kwargs.empty?
        end

        #: (Array[value] args) -> Hash[value, value]?
        def kept_keywords(args)
          last = args.last
          return unless ::Hash === last && ::Hash.ruby2_keywords_hash?(last)

          args.pop
          ::Hash[last] unless last.empty?
        end

        # A call can reach a private method when it has no receiver or its
        # receiver is the literal `self`, as in ruby.
        def private_call?(node) = node.recv.nil? || node.recv.is_a?(Hir::SelfRef)

        # Whether the build made the send, so the core's own method answers
        # it (Lower's `built_send?`).
        def built_send?(node) = node.recv.is_a?(Hir::Core) && node.name != :new

        def block_for(node, line, ctx)
          case node
          when nil then nil
          when Hir::Block then make_proc(node, ctx, lambda: false)
          when Hir::BlockPass then World.block_pass(ctx, line, walk(node.value, ctx))
          else walk(node, ctx)
          end
        end

        # Yields the block of one call at `line` (`block_for`), and returns
        # the value of the call, or that of a `break` in a block literal.
        #: (untyped node, Integer line, Ctx ctx) { (Proc?) -> value } -> value
        def with_block(node, line, ctx)
          return yield block_for(node, line, ctx) unless node.is_a?(Hir::Block) && jumps(node).include?(:break)

          site = ::Object.new
          block = make_proc(node, ctx, lambda: false, site: site)
          landing(site, true) { yield block }
        end

        # One send. `vcall` marks a bare identifier: if no method is found,
        # the error is a NameError, not a NoMethodError. `core` marks one
        # that the build made.
        # @rbs ctx: Ctx
        # @rbs line: Integer
        # @rbs recv: value
        # @rbs name: Symbol
        # @rbs args: Array[value]
        # @rbs kwargs: Hash[Symbol, value]?
        # @rbs block: Proc?
        # @rbs private: bool
        # @rbs vcall: bool
        # @rbs core: bool
        # @rbs return: value
        def call(ctx, line, recv, name, args, kwargs = nil, block = nil, private: false, vcall: false, core: false)
          World.walk_send(ctx, line, recv, name, args, kwargs: kwargs, blk: block, private: private, vcall: vcall,
                                                       core: core, internal: @internal, new: name == :new && !@plain_new)
        end

        # Blocks. A block is a Proc whose body the interpreter walks. `site`
        # is the place of the call that got it, which a `break` ends.
        # `home` is the lexical scope of all frames of this file. If a block
        # runs under a different scope, `class_eval`, `instance_eval`,
        # `class_exec` or `instance_exec` called it with a different self
        # and definee. Compiled code can do this to an interpreted block:
        # `Forwardable` evaluates a string to a proc and gives it to
        # `module_eval`. The interpreter then uses that self and scope.
        #: (Hir::Block node, Ctx ctx, lambda: bool, ?site: untyped) -> Proc
        def make_proc(node, ctx, lambda:, site: nil)
          tree = self
          home = World.cref
          meta = scope_meta(node, :block, nil, nil, ctx.meta)
          # Only the literal makes a lambda: `Kernel#lambda` refuses a Proc
          # that is not its literal block. Either can run as the other
          # (World.lambda?).
          made = if lambda
                   ->(*args, **kwargs, &blk) { tree.__send__(:run_block, node, ctx, meta, args, kwargs, blk, lambda: World.lambda?, site: nil, home: home, here: World.cref, self_: self) }
                 else
                   proc { |*args, **kwargs, &blk| tree.__send__(:run_block, node, ctx, meta, args, kwargs, blk, lambda: World.lambda?, site: site, home: home, here: World.cref, self_: self) }
                 end
          World.walk_proc(made, ctx.self_, Walked.new(self, node, ctx, meta))
        end

        # `home` and `here` are crefs (`World.cref`). `self_` is the self
        # that the Proc runs with, which a define_method or a Ractor
        # replaces too; on CRuby it is this Tree, unless something did.
        # @rbs node: Hir::Block
        # @rbs ctx: Ctx
        # @rbs meta: Integer
        # @rbs args: Array[value]
        # @rbs kwargs: Hash[Symbol, value]?
        # @rbs blk: Proc?
        # @rbs lambda: bool
        # @rbs site: untyped
        # @rbs home: cref
        # @rbs here: cref
        # @rbs self_: value
        # @rbs return: value
        def run_block(node, ctx, meta, args, kwargs, blk, lambda:, site:, home:, here:, self_:)
          # The ensure reads these, so they have their types there too.
          outer = World.walk_enter(@box)
          self_ = ctx.self_ if World.same?(self_, self)
          if !World.same?(here, home)
            ctx = ctx.with(self_: self_, cref: World.walk_cref(here, ctx.cref))
          elsif !World.same?(self_, ctx.self_)
            ctx = ctx.with(self_: self_)
          end
          scope = open_scope(node, ctx.chain)
          # A `yield` in a block calls the block of the method that
          # contains the block. A block passed to the block itself is only
          # in its `&blk` parameter.
          inner = ctx.with(chain: [scope, *ctx.chain], turn: scope, meta: meta,
                           # A lambda, and a block that runs as a method, is
                           # what its `return` and its `break` end.
                           home: lambda ? scope : ctx.home, site: lambda ? scope : site)
          jumps = jumps(node)
          body = nil #: untyped
          value = nil
          value = landing(scope, jumps.include?(:next) || (lambda && !jumps.empty?)) do
            if body
              body = redo_body(node.body)
            else
              bind(node, scope, args, kwargs, blk, inner, strict: lambda, spread: !lambda)
              fire(:b_call, inner, node.line, lambda: lambda)
              body = node.body || Hir::Seq.new([], node.line)
            end
            walk(body, inner)
          end
        ensure
          fire(:b_return, inner, node.end_line || node.line, value, lambda: lambda) if inner
          World.walk_leave(outer)
        end

        # What a `redo` in a block runs again: its body, or in a `for` loop
        # the part after the binding of the variable.
        #: (untyped body) -> untyped
        def redo_body(body)
          at = body.is_a?(Hir::Seq) ? body.stmts.index { |stmt| stmt.is_a?(Hir::RedoPoint) } : nil
          at ? Hir::Seq.new(body.stmts.drop(at + 1), body.line) : body
        end

        # Method definition. Each call walks the body, in the lexical scope
        # of the `def`.
        def define(node, ctx)
          owner = node.receiver ? World.singleton_of(ctx, node.line, walk(node.receiver, ctx), false) : World.definee(ctx, node.line)
          tree = self
          cref = ctx.cref
          meta = scope_meta(node, :def, node.name, owner, nil)
          body = proc do |*args, **kwargs, &blk|
            tree.__send__(:run_method, node, self, cref, meta, args, kwargs, blk)
          end
          World.walk_proc(body, self, Walked.new(self, node, nil, meta))
          World.method_define(ctx, node.line, owner, node.name, body, !node.receiver.nil?, node.cover)
          node.name
        end

        # A method or a block that the walk made can run after the eval
        # that made it returned, when compiled code calls it (rubygems'
        # Kernel#require, which rubygems evals). While it runs, the program
        # is the caller of the runtime, as in `Interpreter.evaluate`
        # (`World.walk_enter`): a constant that it defines on Object and a
        # file that it requires are the program's, not hidden.
        def run_method(node, self_, cref, meta, args, kwargs, blk)
          outer = World.walk_enter(@box)
          scope = open_scope(node)
          ctx = Ctx.new(self_: self_, cref: cref, chain: [scope], block: blk, svars: [nil, nil], meta: meta,
                        home: scope, site: nil, turn: nil, start: nil)
          value = nil
          value = landing(scope, jumps(node).include?(:return)) do
            bind(node, scope, args, kwargs, blk, ctx, strict: true, spread: false)
            fire(:call, ctx, node.line)
            walk(node.body, ctx)
          end
        ensure
          fire(:return, ctx, node.end_line || node.line, value) if ctx
          World.walk_leave(outer)
        end

        def module_def(node, ctx)
          base = if node.scope == :top then ::Object
                 elsif node.scope then walk(node.scope, ctx)
                 else World.cref_klass(World.cref_lexical(ctx.cref))
                 end
          # The kernel opens or defines it as compiled code does: a new
          # class has its name before the superclass's `inherited` runs.
          scoped = !node.scope.nil?
          mod = if node.is_a?(Hir::ClassDef)
                  sup = node.superclass && walk(node.superclass, ctx)
                  World.class_define(ctx, node.line, base, node.name, sup, !node.superclass.nil?, scoped)
                else
                  World.module_define(ctx, node.line, base, node.name, scoped)
                end
          World.under(ctx, node.line) { run_body(node, mod, ctx) }
        end

        def singleton_def(node, ctx)
          mod = World.singleton_of(ctx, node.line, walk(node.target, ctx), true)
          World.under(ctx, node.line) { run_body(node, mod, ctx) }
        end

        # A class, module or singleton class body: its own scope, its own
        # self, and a lexical scope one level inside the enclosing scope.
        # It runs under the frame of the code around it, as a call does.
        def run_body(node, mod, ctx)
          kind = case node
                 when Hir::ClassDef then :class
                 when Hir::ModuleDef then :module
                 else :sclass
                 end
          meta = scope_meta(node, kind, kind == :sclass ? nil : node.name, nil, ctx.meta)
          # A `return` in a block of the body, or straight in a `class <<
          # obj` body, ends the method around it.
          inner = Ctx.new(self_: mod, cref: World.cref_push(mod, ctx.cref), chain: [open_scope(node)], block: nil, svars: [nil, nil], meta: meta,
                          home: ctx.home, site: nil, turn: nil, start: nil)
          # A `class << obj` body fires neither :class nor :end, as in ruby.
          return walk(node.body, inner) if kind == :sclass

          fire(:class, inner, node.line)
          begin
            walk(node.body, inner)
          ensure
            fire(:end, inner, node.end_line || node.line)
          end
        end

        # `begin ... rescue ... else ... ensure ... end`. A `retry` in a rescue
        # clause runs the code again, and the `ensure` part after all of it.
        def begin_node(node, ctx)
          start = ::Object.new
          landing(start, jumps(node).include?(:retry)) { rescued(node, ctx, start) }
        ensure
          walk(node.ensure_body, ctx) if node.ensure_body
        end

        # The same without its `ensure` part, which `retry` can run again
        # from `start`. No clause covers the `else` part.
        #: (Hir::Begin node, Ctx ctx, untyped start) -> value
        def rescued(node, ctx, start)
          begin
            value = walk(node.body, ctx)
          rescue ::Exception => e # rubocop:disable Lint/RescueException
            clause = node.rescues.find { |r| catches?(r, e, ctx) } or raise
            write_target(clause.target, e, ctx) if clause.target
            return walk(clause.body, rescue_ctx(ctx.with(start: start), node.line))
          end
          node.else_body ? walk(node.else_body, ctx) : value
        end

        # The context of a rescue clause of the `begin` at `line`: CRuby runs
        # the clause in a frame of its own, which a caller list counts
        # (World.rescue_meta).
        #: (Ctx ctx, Integer line) -> Ctx
        def rescue_ctx(ctx, line)
          metas = Eval.walk_metas
          ctx.with(meta: metas[[:rescue, ctx.meta, line]] ||= World.rescue_meta(ctx.meta, line))
        end

        # Whether the clause catches `error`. Each class of the clause runs
        # only when the ones before it do not match.
        def catches?(clause, error, ctx)
          return truthy?(World.catches?(ctx, clause.line, error, ::StandardError)) if clause.classes.empty?

          clause.classes.any? do |node|
            classes = node.is_a?(Hir::Splat) ? World.splat(ctx, clause.line, walk(node.value, ctx)) : [walk(node, ctx)]
            classes.any? { |klass| truthy?(World.catches?(ctx, clause.line, error, klass)) }
          end
        end

        def case_node(node, ctx)
          refuse(node, "a case under a refinement") if node.subject && node.using
          subject = node.subject ? [walk(node.subject, ctx)] : nil
          node.clauses.each do |values, body|
            return walk(body, ctx) if values.any? { |v| matches?(v, subject, ctx) }
          end
          walk(node.else_body, ctx)
        end

        # Tests one `when` value against the subject, or tests its truth
        # when the `case` has no subject. A `*splat` tests each element.
        # `===` is a send, so a program's own `===` answers, as in ruby.
        def matches?(value, subject, ctx)
          patterns = value.is_a?(Hir::Splat) ? World.splat(ctx, value.line, walk(value.value, ctx)) : [walk(value, ctx)]
          patterns.any? { |v| truthy?(subject ? call(ctx, value.line, v, :===, subject) : v) }
        end

        # A :line or :branch_jump event: one run of its line, in the
        # Coverage row of this walk. The walk takes a row of its own, as
        # each compiled file and eval has one, once Coverage is set up: a
        # row that Coverage measures for a loaded file, and for an eval
        # under `eval: true`. The event of an ensure body that compiles to
        # nothing waits for the path that runs the body, which the walk does
        # not follow, so it counts no line.
        # A :line event fires the TracePoints that listen too, as compiled
        # code's does.
        #: (Hir::Trace node, Ctx ctx) -> nil
        def trace(node, ctx)
          return nil unless node.event == :line || node.event == :branch_jump

          @coverage_row ||= World.coverage_begin(@file, @loaded)
          World.coverage_line(@coverage_row, node.line, node.event == :branch_jump) if @coverage_row
          fire(:line, ctx, node.line) if node.event == :line
          nil
        end

        # ruby's RUBY_EVENT_* bits (Lower::Function::Tracing::EVENTS), and
        # the bit of a lambda's block events (the kernel's TRACE_LAMBDA).
        EVENTS = { line: 0x1, class: 0x2, end: 0x4, call: 0x8, return: 0x10, b_call: 0x100, b_return: 0x200 }.freeze
        LAMBDA = 1 << 32

        # Fires `event` of the walked scope of `ctx` at `line`, with a
        # closing event's `value`, as the compiler's Tracing does.
        #: (Symbol event, Ctx ctx, Integer? line, ?untyped value, ?lambda: bool) -> untyped
        def fire(event, ctx, line, value = nil, lambda: false)
          return value unless line

          World.walk_trace(ctx, line, EVENTS.fetch(event) | (lambda ? LAMBDA : 0), value)
        end

        # The branch of a safe call (`recv&.name`) that Coverage counts: the
        # call, or for a nil receiver the nil one. `self&.x` counts the
        # call, as the compiler's does (Function#safe_call).
        #: (Hir::Send node, untyped recv) -> void
        def cover_safe(node, recv)
          covers = node.covers or return
          World.coverage_branch((recv.nil? && !node.recv.is_a?(Hir::SelfRef) ? covers.last : covers.first).id)
        end

        # `a, (b, *c), *d, e = value`.
        # The receivers and arguments of its send targets, and the scopes
        # of its constants, are evaluated left to right before the value,
        # as the compiler stages them.
        def multi_assign(node, ctx)
          prepared = {} #: Hash[Hir::node, untyped]
          prepared.compare_by_identity
          prepare(node.target, prepared, ctx)
          value = walk(node.value, ctx)
          spread(node.target, World.values(ctx, node.target.line, value), ctx, prepared)
          value
        end

        #: (Hir::node | :implicit | nil target, Hash[Hir::node, untyped] prepared, Ctx ctx) -> void
        def prepare(target, prepared, ctx)
          case target
          when Hir::MultiTarget
            target.lefts.each { |t| prepare(t, prepared, ctx) }
            prepare(target.rest, prepared, ctx)
            target.rights.each { |t| prepare(t, prepared, ctx) }
          when Hir::Send then prepared[target] = send_parts(target, ctx)
          when Hir::ConstWrite then prepared[target] = const_base(target, ctx)
          end
        end

        #: (Hir::MultiTarget target, Array[value] values, Ctx ctx, ?Hash[Hir::node, untyped]? prepared) -> Array[value]
        def spread(target, values, ctx, prepared = nil)
          values = values.dup
          target.lefts.each { |t| write_target(t, values.shift, ctx, prepared) }
          rest = target.rest
          if rest
            take = values.size - target.rights.size
            taken = [] #: Array[value]
            taken = values.shift(take) if take.positive?
            write_target(rest, taken, ctx, prepared) unless rest == :implicit
          end
          target.rights.each { |t| write_target(t, values.shift, ctx, prepared) }
          values
        end

        # One target of a multiple assignment, of a rescue `=> e`, or of a
        # destructuring parameter: a local, a variable, a constant, a
        # `h[k]` or an attribute, or a nested target.
        def write_target(target, value, ctx, prepared = nil)
          case target
          when Hir::Assign then write_local(target, value, ctx)
          when Hir::IvarWrite then ivar_write(target, value, ctx)
          when Hir::GvarWrite then gvar_write(target, value, ctx)
          when Hir::CvarWrite then World.cvar_set(ctx, target.line, target.name, value)
          when Hir::ConstWrite then const_store(target, prepared&.key?(target) ? prepared[target] : const_base(target, ctx), value, ctx)
          when Hir::MultiTarget then spread(target, World.values(ctx, target.line, value), ctx, prepared)
          when Hir::Send then write_send(target, value, ctx, prepared&.fetch(target, nil))
          else refuse(target, "#{target.class.name.split("::").last} as an assignment target")
          end
        end

        def write_send(target, value, ctx, parts = nil)
          recv, args = parts || send_parts(target, ctx)
          # `o&.x = v` writes nothing when `o` is nil.
          return value if target.safe && nil.equal?(recv)

          call(ctx, target.line, recv, target.name, args + [value], private: private_call?(target))
          value
        end

        # The receiver and the arguments of a send target.
        def send_parts(target, ctx) = [target.recv ? walk(target.recv, ctx) : ctx.self_, elements(target.args, target.line, ctx)]

        # A require that the build found the file of: the program's own
        # require, load or require_relative runs at run time with the
        # file's path, as the compiled require runs the file's unit.
        def require_node(node, ctx)
          # Eval support's own require runs the file that the program
          # carries, hidden from the program, as compiled code's does, by
          # the path that the build wrote (Function#require_unit).
          return World.require_hidden(Paths.shown(node.path)) if node.kind == :hidden

          name = node.kind == :load ? :load : :require
          call(ctx, node.line, ctx.self_, name, [node.path], private: true)
        end

        def yield_node(node, ctx)
          args = elements(node.args, node.line, ctx)
          World.walk_yield(ctx, node.line, args, keywords(node, args, ctx))
        end

        # `super(args)`, or a bare `super` in a def, which the build gives
        # the def's parameters as arguments. It passes the block of the
        # method on, but for one of its own (`&nil` is none).
        #: (Hir::Super node, Ctx ctx) -> value
        def super_node(node, ctx)
          args = elements(node.args, node.line, ctx)
          kwargs = keywords(node, args, ctx)
          with_block(node.block, node.line, ctx) do |block|
            World.walk_super(ctx, node.line, args, kwargs: kwargs, blk: node.block ? block : ctx.block, bare: node.in_block ? true : false)
          end
        end

        # The text that `defined?` gives for each kind (Hir::Defined#kind).
        DEFINED = {
          local: "local-variable", ivar: "instance-variable", gvar: "global-variable", global: "global-variable",
          backref: "global-variable", attrasgn: "method", cvar: "class variable",
          const: "constant", method: "method", yield: "yield", super: "super", self: "self", nil: "nil",
          true: "true", false: "false", assignment: "assignment", expression: "expression", list: "expression"
        }.freeze

        # The kinds whose test runs code of the program: an error in it
        # gives nil. The other tests raise nothing that ruby drops.
        GUARDED = %i[cvar const method attrasgn super list].freeze

        # `defined?(...)`: the same string that ruby returns, or nil.
        def defined_node(node, ctx)
          DEFINED.fetch(node.kind) if defined_as?(node, ctx)
        rescue ::Exception # rubocop:disable Lint/RescueException -- as the guard of CRuby's compiler
          raise unless GUARDED.include?(node.kind)

          nil
        end

        # The test of a `defined?`. A kind with no test here is always
        # defined: the parser makes a name a local only where it is one.
        #: (untyped node, Ctx ctx) -> bool
        def defined_as?(node, ctx)
          case node.kind
          when :ivar then truthy?(World.ivar_defined?(ctx.self_, node.target))
          when :gvar then truthy?(World.gvar_defined?(ctx, node.line, node.target))
          when :backref then truthy?(walk(node.target, ctx))
          when :cvar then truthy?(World.cvar_defined?(ctx, node.line, node.target))
          when :const then const_defined?(node.target, ctx)
          when :method, :attrasgn then !defined_receiver(node.target, ctx).nil?
          when :list then node.target.all? { |part| part_defined?(part, ctx) }
          when :yield then !ctx.block.nil?
          when :super then truthy?(World.super_defined?(ctx, node.line))
          else true
          end
        end

        # Whether an expression that is a receiver, an argument or an
        # element is defined: a name by its form, and any other one is.
        def part_defined?(part, ctx)
          case part
          when Hir::Send then !defined_receiver(part, ctx).nil?
          when Hir::Splat then part_defined?(part.value, ctx)
          when Hir::ArrayLit then part.elements.all? { |element| part_defined?(element, ctx) }
          when Hir::HashLit then part.pairs.compact.all? { |pair| part_defined?(pair.is_a?(Hir::HashSplat) ? pair.value : pair, ctx) }
          when Hir::ConstRead then const_defined?(part, ctx)
          when Hir::IvarRead then defined_as?(Hir::Defined.new(:ivar, part.name, part.line), ctx)
          when Hir::GvarRead then defined_as?(Hir::Defined.new(:gvar, part.name, part.line), ctx)
          when Hir::CvarRead then defined_as?(Hir::Defined.new(:cvar, part.name, part.line), ctx)
          else true
          end
        end

        # `A::B` tests `A` first, so an undefined `A` is not read.
        def const_defined?(node, ctx)
          return truthy?(World.const_defined?(ctx, node.line, node.name)) if node.scope.nil?
          return truthy?(World.const_defined_at?(ctx, node.line, ::Object, node.name)) if node.scope == :top

          part_defined?(node.scope, ctx) && truthy?(World.const_defined_at?(ctx, node.line, walk(node.scope, ctx), node.name))
        end

        # The receiver of the call `node`, in an Array, when a method can
        # answer it and its arguments are defined; else nil. The arguments
        # do not run. A receiver runs once, also when it is a call that
        # needs the same test.
        #: (Hir::Send node, Ctx ctx) -> Array[value]?
        def defined_receiver(node, ctx)
          return nil unless [*node.args, node.kwargs].compact.all? { |part| part_defined?(part, ctx) }

          recv = node.recv
          if recv.nil? then held = [ctx.self_]
          elsif recv.is_a?(Hir::Send) && recv.recv && !recv.recv.is_a?(Hir::SelfRef) && !recv.safe
            inner = defined_receiver(recv, ctx) or return nil
            held = [send_to(recv, inner.first, ctx)]
          elsif part_defined?(recv, ctx) then held = [walk(recv, ctx)]
          end
          held if held && truthy?(World.method_defined?(ctx, node.line, held.first, node.name, !recv.nil?))
        end

        # `recv[args] op= value` and `recv.name op= value`: the receiver
        # and the arguments are evaluated only once.
        def index_op_assign(node, ctx)
          recv = walk(node.recv, ctx)
          args = elements(node.args, node.line, ctx)
          current = call(ctx, node.line, recv, :[], args, private: private_call?(node))
          return current if short_circuit?(node.op, current)

          value = combined(node, current, ctx)
          call(ctx, node.line, recv, :[]=, args + [value], private: private_call?(node))
          value
        end

        def attr_op_assign(node, ctx)
          recv = walk(node.recv, ctx)
          return nil if node.safe && nil.equal?(recv)

          current = call(ctx, node.line, recv, node.name, [], private: private_call?(node))
          return current if short_circuit?(node.op, current)

          value = combined(node, current, ctx)
          call(ctx, node.line, recv, :"#{node.name}=", [value], private: private_call?(node))
          value
        end

        def short_circuit?(op, current) = (op == :or && truthy?(current)) || (op == :and && !truthy?(current))

        # The new value of the op-assign `node` whose place has `current`.
        def combined(node, current, ctx)
          value = walk(node.value, ctx)
          node.op == :or || node.op == :and ? value : call(ctx, node.line, current, node.op, [value])
        end

        def alias_node(ctx, line, new_name, old_name)
          World.method_alias(ctx, line, new_name, old_name)
          nil
        end

        def undef_node(ctx, line, names)
          names.each { |name| World.method_undef(ctx, line, name) }
          nil
        end

        # `END { }`: the body runs only the first time that execution gets
        # to the site.
        #: (Hir::Once node, Ctx ctx) -> nil
        def once(node, ctx)
          run = false
          site(node) { run = true }
          walk(node.body, ctx) if run
          nil
        end

        # The parameters of the def or the block `node`. `args` are the
        # positional arguments, and `kwargs` are the keywords or nil.
        # `strict` turns on the arity check: a method and a lambda do it, a
        # block does not. An error of the arguments names the line of `node`,
        # as in ruby, but for one that only a `**nil` gives.
        # @rbs node: Hir::Block | Hir::Def
        # @rbs scope: Scope
        # @rbs args: Array[value]
        # @rbs kwargs: Hash[Symbol, value]?
        # @rbs blk: Proc?
        # @rbs ctx: Ctx
        # @rbs strict: bool
        # @rbs spread: bool
        # @rbs return: void
        def bind(node, scope, args, kwargs, blk, ctx, strict:, spread:)
          params = node.params
          args = args.dup
          kwargs = nil if kwargs && kwargs.empty?
          raise ::ArgumentError, "no keywords accepted" if kwargs && params.kwrest == :nokey

          if kwargs && !keyworded?(params)
            args << (@keeping.key?(node) ? ::Hash.ruby2_keywords_hash(kwargs) : kwargs)
            kwargs = nil
          end
          args = World.values(ctx, node.line, args.first) if spread && args.size == 1 && params.spread?
          wrong = (arity_error(params, args.size) if strict) || keyword_error(params, kwargs || {})
          wrong ||= "no block accepted" if blk && params.no_block?
          World.under(ctx, node.line) { raise ::ArgumentError, wrong } if wrong
          bind_given(params, scope, args, kwargs || {}, blk, ctx)
        end

        # Binds what the call gave, then runs the defaults in order, and
        # takes the patterns, `(a, b)`, apart at last, as ruby does. Of the
        # parameters with one name, such as `_`, the first is the local.
        #: (Hir::Params params, Scope scope, Array[value] args, Hash[Symbol, value] kwargs, Proc? blk, Ctx ctx) -> void
        def bind_given(params, scope, args, kwargs, blk, ctx)
          values = bind_positional(params, scope, args)
          taken = params.required + params.optional.map(&:first) + params.post + [params.rest].compact
          late = bind_keywords(params, scope, kwargs, taken, ctx)
          block = params.block
          scope.set(block, blk) unless block.nil? || params.no_block? || taken.include?(block)
          params.optional.each { |name, default| scope.set(name, values.empty? ? walk(default, ctx) : values.shift) }
          late.each { |name, default| scope.set(name, walk(default, ctx)) }
          params.patterns.each { |t| spread(t, World.values(ctx, t.line, scope.get(Hir::Params.local(t))), ctx) }
        end

        def keyworded?(params) = !params.keywords.empty? || !params.kwrest.nil?

        # Binds the required, rest and post parameters. Returns the values of
        # the optional ones.
        #: (Hir::Params params, Scope scope, Array[value] args) -> Array[value]
        def bind_positional(params, scope, args)
          args = args.dup
          params.required.each { |t| scope.set(Hir::Params.local(t), args.shift) }
          values = args.shift([args.size - params.post.size, 0].max.clamp(0, params.optional.size))
          rest = params.rest
          scope.set(rest, args.shift([args.size - params.post.size, 0].max)) if rest && params.rest?
          params.post.each { |t| scope.set(Hir::Params.local(t), args.shift) }
          values
        end

        # Binds the keywords that the call gave, and those with a default that
        # is ready (`Hir::Params.ready?`), but no name in `taken`, to which
        # it adds the names. Returns the other keywords with their defaults.
        #: (Hir::Params params, Scope scope, Hash[Symbol, value] kwargs, Array[Hir::param] taken, Ctx ctx) -> Array[[Symbol, Hir::node?]]
        def bind_keywords(params, scope, kwargs, taken, ctx)
          late, early = params.keywords.partition { |name, default| !kwargs.key?(name) && !Hir::Params.ready?(default) }
          early.each { |name, default| scope.set(name, kwargs.fetch(name) { walk(default, ctx) }) unless taken.include?(name) }
          names = params.keywords.map(&:first)
          taken.concat(names)
          kwrest = params.kwrest
          return late if kwrest.nil?

          scope.set(kwrest, kwargs.except(*names)) unless kwrest == :nokey || taken.include?(kwrest)
          taken << kwrest
          late
        end

        # The error of a required keyword that `kwargs` lacks, or of one that
        # the parameters do not have, or nil. It comes before a default
        # value runs. A proc takes no other keywords than a method does.
        #: (Hir::Params params, Hash[Symbol, value] kwargs) -> String?
        def keyword_error(params, kwargs)
          kind = "missing"
          names = params.required_keywords.reject { |name| kwargs.key?(name) }
          if names.empty? && !params.kwrest
            kind = "unknown"
            names = kwargs.keys - params.keywords.map(&:first)
          end
          "#{kind} keyword#{"s" if names.size > 1}: #{names.map(&:inspect).join(", ")}" unless names.empty?
        end

        # The error of a wrong number of arguments, or nil.
        #: (Hir::Params params, Integer count) -> String?
        def arity_error(params, count)
          min = params.min_args
          max = params.max_args
          return if count >= min && (max.nil? || count <= max)

          names = params.required_keywords
          keywords = "; required keyword#{"s" if names.size > 1}: #{names.join(", ")}" unless names.empty?
          "wrong number of arguments (given #{count}, expected #{arity_text(min, max)}#{keywords})"
        end

        def arity_text(min, max)
          return "#{min}+" if max.nil?
          return min.to_s if min == max

          "#{min}..#{max}"
        end
      end
    end
  end
end
