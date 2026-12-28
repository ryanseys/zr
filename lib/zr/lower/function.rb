# frozen_string_literal: true

require_relative "../ir"
require_relative "../machine/description"
require_relative "scope"
require_relative "function/expressions"
require_relative "function/definitions"
require_relative "function/call_site"
require_relative "function/loop"
require_relative "function/sends"
require_relative "function/sends/refinements"
require_relative "function/sends/in_place"
require_relative "function/sends/arith"
require_relative "function/control"
require_relative "function/regions"
require_relative "function/params"
require_relative "function/targets"
require_relative "function/defined"
require_relative "function/tracing"
require_relative "function/inline"
require_relative "function/iterators"

module Zr
  class Lower
    # One IR function for one Ruby scope: the toplevel (`kind` :main, no
    # parameters), a method (:def, the method ABI), a class or module body
    # (:class or :module, taking the class and the cref) or a block
    # (:block, taking its Proc, the arguments and a block).
    #
    # Every function keeps a frame record in its frame. It contains the
    # locals, and the slots that a send fills with its receiver and
    # arguments while the next argument is evaluated. So the collector
    # sees every Value that the function keeps across a call. The record
    # refers to its FrameMeta and contains the current line, for
    # backtraces. If a call returns `undef`, an unwind is pending: the
    # function leaves through its landing block and also returns `undef`.
    #
    # A scope that contains a block keeps its locals in an Env cell, in
    # the record's first slot, and the block reads and writes them there.
    # A block gets outer locals through its Proc's env chain.
    class Function
      # @rbs @l: Lower
      # @rbs @name: String
      # @rbs @twin: String?
      # @rbs @twin_of: String?
      # @rbs @locals: Array[Symbol]
      # @rbs @body: Hir::node?
      # @rbs @def: Hir::owner?
      # @rbs @kind: kind
      # @rbs @direct: bool
      # @rbs @outer: Function | Outer | nil
      # @rbs @lexical: Function?
      # @rbs @frame: Machine::Layout
      # @rbs @task: Machine::Layout
      # @rbs @cref_layout: Machine::Layout
      # @rbs @proc_layout: Machine::Layout
      # @rbs @env_layout: Machine::Layout
      # @rbs @slot_of: Hash[Symbol, Integer]
      # @rbs @kw_mut: String?
      # @rbs @forwards: bool?
      # @rbs @forward_at: Integer?
      # @rbs @forwarding: bool?
      # @rbs @captures: Hash[Symbol, Integer]
      # @rbs @writes: Array[Symbol]
      # @rbs @has_env: bool
      # @rbs @raw_block: Symbol?
      # @rbs @sites: Integer
      # @rbs @loops: Array[Loop]
      # @rbs @regions: Array[Regions::Region]
      # @rbs @ensure_path: Symbol
      # @rbs @jump_line: Integer?
      # @rbs @retries: Array[[String, Integer, Integer]]
      # @rbs @rescue_lines: Array[Integer]
      # @rbs @rescue_rows: Hash[Integer, Array[Integer]]
      # @rbs @trace_lines: Array[Integer]
      # @rbs @f: IR::Function
      # @rbs @base: Integer
      # @rbs @nvalues: Integer
      # @rbs @sp: Integer
      # @rbs @record: String
      # @rbs @rec: String
      # @rbs @task_addr: String
      # @rbs @prev: String
      # @rbs @meta: String
      # @rbs @blocks: Integer
      # @rbs @line: Integer?
      # @rbs @proc: String
      # @rbs @qnil: String
      # @rbs @self: String
      # @rbs @cref: String
      # @rbs @blk: String
      # @rbs @env: String
      # @rbs @body_label: String?
      # @rbs @attributes: Array[Symbol]?
      # @rbs @bindings: Hash[Symbol, Integer]?
      # @rbs @bound: Array[Symbol]?
      # @rbs @funcalls: Hash[Hir::Send, bool]?
      # @rbs @keywords: Hash[Hir::HashLit, Symbol]?
      # @rbs @landing: String?
      # @rbs @inline_scope: Iterators::InlineScope?
      # @rbs @line_rec: String?
      # @rbs @inline: Inline::Site?
      # @rbs @scope_reads_backref: bool?
      # @rbs @native_operators: bool?
      # @rbs @native_each: bool?
      # @rbs @sends_all: bool?

      include Expressions
      include Definitions
      include Sends
      include Control
      include Regions
      include Params
      include Targets
      include Defined
      include Tracing
      include Inline
      include Iterators

      KINDS = { main: "KIND_MAIN", top: "KIND_TOP", def: "KIND_DEF", class: "KIND_CLASS", module: "KIND_MODULE", sclass: "KIND_SCLASS", block: "KIND_BLOCK", eval: "KIND_EVAL" }.freeze #: Hash[kind, String]
      # The maximum arguments that a direct entry takes in registers.
      # `direct0` to `direct4` are its ABIs, one for each count
      # (lib/zr/runtime/kernel/class.rb).
      DIRECT_ARGS = 4
      ABI = { main: [], #: Array[String]
              top: [], #: Array[String]
              def: %w[i64 i64 i64 i64 i64 i64], class: %w[i64 i64], module: %w[i64 i64], sclass: %w[i64 i64], block: %w[i64 i64 i64 i64], eval: %w[i64 i64 i64 i64],
              **(0..DIRECT_ARGS).to_h { |n| [:"direct#{n}", Array.new(4 + n, "i64")] } }.freeze #: Hash[Symbol, Array[String]]
      #: (Integer n) -> Symbol
      def self.direct_abi(n) = :"direct#{n}"

      # The `&b` parameter bound to the block as given (a Proc that can
      # still be on the caller's stack), or nil (`Params#raw_block?`).
      attr_reader :meta #: String
      attr_reader :outer #: Function | Outer | nil
      attr_reader :kind #: kind
      attr_reader :raw_block #: Symbol?

      # The Def, Block or body node this function came from.
      #: () -> Hir::owner?
      def def_node
        @def
      end

      # Whether a def uses the direct ABI (`ABI[:direct]`): only required
      # positionals, four at most, and no pattern. A site that passes that
      # many arguments proves the count, so the def reads them from
      # registers with no keyword word and no count check
      # (lib/zr/runtime/kernel/class.rb, MEntry.direct). A traced program's defs
      # use the generic ABI, because its hooks read every frame the same way.
      #: (Hir::Def node, Lower lower) -> bool
      def self.direct_def?(node, lower)
        p = node.params
        !lower.traced? && p.plain? && p.required.size <= DIRECT_ARGS && p.required.none?(Hir::MultiTarget)
      end

      # A block can have a twin (`Lower#block`): `twin` names it in the
      # block's meta, and the twin itself has `twin_of`, the block's name.
      # The twin takes the method signature from a send of the
      # `define_method` entry. It uses the block's meta and tables, and it
      # makes the frame that `zr_bmethod_fn` and the block make together,
      # with no Proc copy: self is the receiver, the cref is the entry's,
      # and it is always a lambda. It reads the env and the block from the
      # entry's Proc.
      #
      # @rbs lower: Lower
      # @rbs name: String
      # @rbs locals: Array[Symbol]
      # @rbs body: Hir::node?
      # @rbs node: Hir::owner?
      # @rbs kind: kind
      # @rbs outer: Function | Outer | nil
      # @rbs twin: String?
      # @rbs twin_of: String?
      # @rbs lexical: Function?
      # @rbs return: void
      def initialize(lower, name, locals, body, node, kind, outer: nil, twin: nil, twin_of: nil, lexical: nil)
        @l = lower
        @lexical = lexical
        @name = name
        @twin = twin
        @twin_of = twin_of
        @locals = locals
        @body = body
        @def = node
        @kind = kind
        @direct = kind == :def && node.is_a?(Hir::Def) && Function.direct_def?(node, lower)
        @outer = outer
        @frame = lower.layout("Frame")
        @task = lower.layout("Task")
        @cref_layout = lower.layout("RCref")
        @proc_layout = lower.layout("RProc")
        @env_layout = lower.layout("REnv")
        @slot_of = locals.each_with_index.to_h
        lower.spell(locals)
        # This scope's captures (outer locals): the depth of each from
        # here, in the order of first use, and the ones that it writes.
        @captures = {}
        @writes = []
        internal = lower.internal?
        @has_env = Hir::Locals.env?(body, @kind, defaults: default_expressions, traced: lower.traced? && !internal, computed: !internal)
        @raw_block = nil
        # A def's scope has a Def, and a block's a Block.
        @raw_block = raw_block?(node.params) ? node.params.block : nil if node.is_a?(Hir::Def) || node.is_a?(Hir::Block)
        @sites = 0
        @loops = []
        @regions = []
        @ensure_path = :none
        @jump_line = nil
        @retries = []
        # The `begin` lines of the rescue clauses that the code being
        # lowered runs in, outermost first, and the clauses of each node
        # whose line the record stores there (Lower#rescues_table).
        @rescue_lines = []
        @rescue_rows = {}
        # The lines of the :line events that the scope fires, in the order
        # they are lowered (Lower#lines_table).
        @trace_lines = []
        abi = if @direct then Function.direct_abi(own_params.required.size)
              elsif twin_of then :def
              else kind
              end
        @f = IR::Function.new(name, ABI.fetch(abi), "i64")
        # The prologue (`enter`) sets the record's sizes and the IR names
        # of its values. They start here, so every instance has the same
        # ivar order (lib/zr/runtime/kernel/cache.rb, guessed_ivar_row).
        @base = 0
        @nvalues = 0
        @sp = 0
        @record = ""
        @rec = ""
        @task_addr = ""
        @prev = ""
        @meta = ""
        @blocks = 0
        @line = nil
        @proc = ""
        @qnil = ""
        @self = ""
        @cref = ""
        @blk = ""
        @env = ""
        # `lower`, only for a block: the label its body jumps to, so a
        # `redo` (Control) can jump back to it.
        @body_label = nil
        # Memoized on first use (`attributes`, `bindings`).
        @attributes = nil
        @bindings = nil
        # `Params#bind`, `Params#repeated?`: the parameter names bound so far.
        @bound = nil
        # `Sends#funcall`: the sends that a bare name turned into a funcall.
        @funcalls = nil
        # `Regions#landing`: this scope's own landing block, made on first use.
        @landing = nil
        # `Iterators#loop_in_place`: the inline scope and record of the
        # block body that runs inline, while it runs.
        @inline_scope = nil
        @line_rec = nil
        # `Inline#inline_body`: the `Inline::Site` of the copy that runs
        # at a call site, while it runs.
        @inline = nil
      end

      #: () -> IR::Function
      def lower
        # @type ivar @body_label: String
        @l.nested_scopes << Lower::Nested.new([], []) if lines_kept?
        enter
        bind_params
        # A method that only recurses has no back edge. So it yields to
        # the scheduler at its entry, after its record contains its
        # arguments.
        preempt if @kind == :def
        trace_open
        cover_method if @kind == :def && method_cover
        ractor_bmethod_check if @twin_of
        if @kind == :block
          @body_label = @f.label
          @f.jump(@body_label)
          switch(@body_label)
        end
        last = expr(@body)
        leave(last) unless @f.terminated?
        land if @landing
        # After the body is lowered, its captures are known, so the
        # captures table that its meta refers to can be written.
        @l.captures_table(@name, capture_rows, (own = @def).is_a?(Hir::Block) && Hir::Locals.yields?(own)) unless @twin_of
        @l.rescues_table(@name, @rescue_rows) unless @twin_of || @rescue_rows.empty?
        keep_lines if lines_kept?
        @l.functions << @f
        @f
      end

      # In a traced build, each scope's meta lists the lines of its :line
      # events, then those of the scopes in it, and the scopes written
      # directly in it. A TracePoint's `target_line` and
      # RubyVM::InstructionSequence#trace_points and #each_child read them.
      # A scope in it finished lowering before this one does, so it is
      # already in `nested`.
      #: () -> bool
      def lines_kept? = traced? && !@twin_of

      #: () -> void
      def keep_lines
        nested = @l.nested_scopes.pop || Lower::Nested.new([], [])
        @l.lines_table(@name, @trace_lines, nested)
        return unless (outer = @l.nested_scopes.last)

        outer.lines.concat(@trace_lines, nested.lines)
        outer.children << "zr_meta_#{@name}"
      end

      # The def-site entry that this scope uses when it makes a method, or
      # nil if the program does not measure coverage. A block also has
      # one, because `define_method` makes a method from a block, and ruby
      # gives that method the block's location.
      #: () -> Integer?
      def method_cover
        d = @def
        d.is_a?(Hir::Def) || d.is_a?(Hir::Block) ? d.cover : nil
      end

      # The parameters of a def's or a block's scope.
      #: () -> Hir::Params
      def own_params
        d = @def
        d.is_a?(Hir::Def) || d.is_a?(Hir::Block) ? d.params : raise(ArgumentError, "a #{@kind} scope has no parameters")
      end

      # The record slot of the local in `node`, `node.depth` scopes up.
      #: (Hir::Local | Hir::Assign node) -> Integer
      def slot_at(node)
        scope_at(node.depth).slot_index(node)
      end

      # A def's entry, block and found node, at their ABI positions.
      #: () -> String
      def arg_entry = @f.args[@direct ? 1 : 3]
      #: () -> String
      def arg_blk = @f.args[@direct ? 2 : 4]
      #: () -> String
      def arg_found = @f.args[@direct ? 3 : 5]

      # The function `depth` block scopes out from this one.
      #: (Integer depth) -> (Function | Iterators::InlineScope | Outer)
      def scope_at(depth)
        # Read only after the test that it is set:
        # @type ivar @inline_scope: Iterators::InlineScope
        fn = self #: Function | Outer
        # A block body that runs inline (`Iterators`): its own scope is
        # first, and this one is a level out.
        if @inline_scope
          return @inline_scope if depth.zero?

          depth -= 1
        end
        depth.times do
          fn = fn.outer #: Function | Outer
        end
        fn
      end

      # The data object the meta emitted for this scope's local names.
      #: () -> String
      def locals_table = "zr_locals_#{@twin_of || @name}"

      # The block that a block function's call gives it.
      #: () -> String
      def call_block = @twin_of ? arg_blk : @f.args[3]

      #: (Hir::Local | Hir::Assign node) -> Integer
      def slot_index(node)
        @slot_of.fetch(node.name) { @l.refuse(node, "#{node.name} is not a local of this scope") }
      end

      private

      # The program's toplevel gives its file to the runtime for `$0`.
      #: () -> void
      def program_start
        file = @f.symbol_value(@f.symbol(@l.file_bytes))
        kernel("zr_program_start", file, imm(@l.shown_file.bytesize), imm(@l.traced? ? 1 : 0))
      end

      # The file's parse-time warnings as the file starts (an eval's as it
      # runs), through Warning.warn and under $VERBOSE as ruby gives them.
      #: () -> void
      def parse_warnings
        @l.warnings.each do |line|
          verbose = line.start_with?(Hir::Build::Loader::VERBOSE_WARNING)
          text = "#{verbose ? line[1..] : line}\n"
          kernel("zr_parse_warning", @f.symbol_value(@f.symbol(@l.literal(text))), imm(text.bytesize), imm(verbose ? 1 : 0))
        end
      end

      # A core def starts with its `Primitive.attr!` attributes
      # (`Hir::CoreDef.attributes`).
      #: () -> Array[Symbol]
      def attributes
        return [] unless @l.internal? && @kind == :def

        @attributes ||= Hir::CoreDef.attributes(@body)
      end
      protected :attributes

      #: () -> bool
      def hidden_def? = attributes.include?(:hidden)

      # Whether this scope is eval support that is not the runtime's
      # (prism, the front end, the eval compiler and walker): ruby's
      # compiler and VM are C, so its frames show in no backtrace
      # (FrameMeta `frameless`), and a call from walked code shows the
      # walked code's own frame (kernel/eval_walk.rb). The frame keeps its
      # kind, so `super`, `binding` and a bare `private` work in it.
      # The eval forms (Kernel#eval, Module#class_eval) are ruby's C
      # methods, whose frames show, so theirs show too. So do the frames of
      # ruby's own library that eval support carries (json's common.rb): a
      # program that requires it runs that code as its own.
      #: () -> bool
      def walker_frame?
        return false unless @l.support? && !@l.internal?

        # zr's own code (the front end and its prism port, the eval
        # compiler and walker), not the other ports of ruby's C libraries
        # (json's parser), whose methods show as C methods do.
        file = @l.file
        ext = "#{Library::Layout::EXT}/"
        own = file.start_with?("#{Paths::ROOT}/lib/zr/") && (!file.start_with?(ext) || file.start_with?("#{ext}prism/"))
        own && !file.match?(EVAL_FORMS)
      end

      # The files of the eval forms (runtime/lib/zr/eval).
      EVAL_FORMS = %r{/zr/eval/(?:interpreter_)?forms\.rb\z}

      # The eval walker's World (runtime/lib/zr/eval/world.rb) does for
      # walked code what compiled code does inline, so its frames read the
      # box of the walk (kernel/box.rb, FRAMELESS_WORLD).
      WORLD = %r{/zr/eval/world\.rb\z}

      # The FrameMeta `frameless` word: 2 for a World function, 1 for a
      # frame that shows in no backtrace, else 0.
      #: () -> Integer
      def frameless_word
        return 2 if @l.file.match?(WORLD)

        attributes.include?(:frameless) || walker_frame? ? 1 : 0
      end

      # Whether this core def keeps its matches in its own `$~`
      # (`Hir::CoreDef.owns_backref?`).
      #: () -> bool
      # Whether this is a program's block in a scope that reads `$~`, `$_`
      # or a part of `$~` (FrameMeta `reads_backref`). The scope is the
      # def, class body or file around the block: its blocks share one
      # `$~`, so one block's match is what another one reads.
      #: () -> bool
      def reads_backref?
        @kind == :block && !@l.internal? && scope_reads_backref?
      end

      #: () -> bool
      def scope_reads_backref?
        outer = @outer
        return outer.scope_reads_backref? if @kind == :block && outer.is_a?(Function)

        known = @scope_reads_backref
        return known unless known.nil?

        @scope_reads_backref = Hir.backref_read?(@body)
      end
      protected :scope_reads_backref?

      def owns_backref?
        return false unless @l.internal? && @kind == :def

        Hir::CoreDef.owns_backref?(@body, extension: @l.extension?)
      end

      # The stored name of the instance variable `name`. The ivars of the
      # runtime, the core library and the extensions are hidden: their
      # names have no `@`, as for CRuby's C fields, so a program cannot
      # see them. A def marked `:ivars` keeps visible names for the ivars
      # that CRuby writes in Ruby. Prism's and openssl's ports do the same
      # (VISIBLE_IVARS).
      #: (Symbol name) -> Symbol
      def ivar_name(name)
        return name unless @l.internal?
        return name if Hir::VISIBLE_IVARS.include?(@l.file)

        # A block's outer scope is a Function: only an eval's is an Outer.
        fn = self #: Function
        while fn.kind == :block && (up = fn.outer).is_a?(Function)
          fn = up
        end
        fn.attributes.include?(:ivars) ? name : name.to_s.delete_prefix("@").to_sym
      end

      # The prologue: the stack check, then link the record into the
      # task's chain, fill its header, set the slots to nil, and make the
      # Env if a block needs one.
      #: () -> void
      def enter
        reserve_record
        link_record
        write_meta
        bind_receivers
        write_header
        start_file
        clear_slots
        make_env if @has_env
      end

      # The record: its locals (or its Env), the slots that its sends
      # stage, and the slots of the prologue.
      #: () -> void
      def reserve_record
        @base = if stack_env? then 1 + @locals.size
                elsif @has_env then 1
                else @locals.size
                end
        @nvalues = @base + [Scope.staging(@body), *default_expressions.map { |e| Scope.staging(e) }].max + prologue_slots
        @sp = @base
        @record = @f.slot(@frame.size + (8 * @nvalues))
        @rec = @f.stack_addr(@record)
        # A block, a binding or an eval reads and writes the slots of the
        # Env, and `zr_env_escape` its first slot. The rest of the record
        # is this function's own, but for two words of the header: the
        # serial, which the kernel gives a frame, and `$~` with `$_`.
        env = [] #: Array[Range[Integer]]
        env << (value_offset(0)...value_offset(stack_env? ? 1 + @locals.size : 1)) if @has_env
        @f.record = IR::Record.new(slot: @record, values: @frame.size, sees: IR::Effects::FRAMES, shared: env,
                                   written: [off(@frame, "serial"), off(@frame, "svars")])
        # The frame belongs to one task, so the task is this one whenever
        # the function runs.
        @task_addr = @f.fetch("i64", static("current_task"), 0, region: :fixed)
      end

      # The stack check, then the record's link to the task's chain. A
      # method gets its own entry and the chain node where it was found
      # (`Machine.sig :method`). Its name and cref come from the entry.
      # Both go into the record before the stack check, so no register
      # keeps them across it.
      #: () -> void
      def link_record
        if @kind == :def
          @f.store(arg_entry, @rec, off(@frame, "entry"))
          @f.store(arg_found, @rec, off(@frame, "defined"))
          @cref = entry_field("cref")
        end
        stack_check
        @prev = @f.fetch("i64", @task_addr, off(@task, "top"))
        @f.store(@prev, @rec, off(@frame, "prev"))
      end

      # The scope's FrameMeta (a twin's is its original's), and the line
      # where the record starts.
      #: () -> void
      def write_meta
        # @type ivar @line: Integer
        d = @def
        line = d ? d.line : 1
        # A traced build gives a file's code its last line, where a debugger
        # looks for the lines that the file can stop on.
        end_line = d&.end_line || (@kind == :top && traced? ? @l.unit_end : 0)
        name = d.is_a?(Hir::ClassDef) || d.is_a?(Hir::ModuleDef) ? d.name : 0
        own = d if d.is_a?(Hir::Def) || d.is_a?(Hir::Block)
        params = own_params if %i[def block].include?(@kind)
        kind = hidden_def? ? "KIND_HIDDEN" : @l.frame_kind(@kind)
        node_id = d ? @l.node_id(d) : 0
        @blocks = block_use
        @meta = if @twin_of
                  "zr_meta_#{@twin_of}"
                else
                  words = Machine::FrameWords.new(line: line, end_line: end_line, node: node_id, arity: params ? params.arity : 0, env: @has_env,
                                         ruby: attributes.include?(:ruby), cover: method_cover, owns_backref: owns_backref?,
                                         reads_backref: reads_backref?, frameless: frameless_word, blocks: @blocks,
                                         using: own&.using, span: own&.span)
                  @l.meta(@name, kind, words, name: name, parent: @outer&.meta, params: params, locals: @locals, twin: @twin,
                                         lexical: @lexical&.meta)
                end
        @f.store(@f.symbol_value(@f.symbol(@meta)), @rec, off(@frame, "meta"))
        @line = (line & LINE_MASK) | (node_id << 32)
        @f.store(imm(@line), @rec, off(@frame, "line"))
      end

      # The scope's self, cref and block, and a block's own Proc. A
      # method's cref came from its entry (`link_record`).
      #: () -> void
      def bind_receivers
        @proc = @twin_of ? entry_field("cref") : @f.args[0] if @kind == :block
        @qnil = imm(@l.const("QNIL"))
        @self = case @kind
                when :main, :top then global("G_MAIN")
                when :block then @twin_of ? @f.args[0] : proc_field("self")
                else @f.args[0]
                end
        unless @kind == :def
          @cref = case @kind
                  when :main, :top then global("G_TOP_CREF")
                  when :block then @twin_of ? twin_cref : proc_field("cref")
                  else @f.args[1]
                  end
        end
        # An eval's block is the block of its calling scope, so a `yield`
        # in the string calls the caller's block.
        @blk = case @kind
               when :def then arg_blk
               when :block then proc_field("blk")
               when :eval then @f.args[3]
               else @qnil
               end
      end

      # The record's header after its meta: self, cref, block, the slots
      # that each kind of scope keeps, and no active refinement.
      #: () -> void
      def write_header
        @f.store(@self, @rec, off(@frame, "self"))
        @f.store(@cref, @rec, off(@frame, "cref"))
        @f.store(@blk, @rec, off(@frame, "blk"))
        # A block's frame keeps its call's block in `defined` (a def's
        # frame keeps the node where it was found). A `define_method` body
        # finds there the block that a `break` leaves through. In `entry` it
        # keeps its Proc, so a `return` in an eval in it sees a lambda.
        unless @kind == :def
          @f.store(@kind == :block && !@twin_of ? @proc : imm(0), @rec, off(@frame, "entry"))
          @f.store(@kind == :block ? call_block : @qnil, @rec, off(@frame, "defined"))
        end
        # The serial is set when something first needs it
        # (`zr_frame_serial`). `$~` and `$_` are made at their first write.
        @f.store(imm(0), @rec, off(@frame, "serial"))
        @f.store(imm(@nvalues), @rec, off(@frame, "nvalues"))
        @f.store(@qnil, @rec, off(@frame, "svars"))
        # An active refinement belongs to the call site, not to the callee.
        # So a new ruby frame starts with none.
        @f.store(@qnil, @task_addr, off(@task, "refine"), region: :task)
      end

      # A program's file starts: `$0`, then its parse warnings.
      #: () -> void
      def start_file
        return if @l.internal?

        program_start if @kind == :main
        parse_warnings if %i[main top eval].include?(@kind)
      end

      # The value slots start as nil, and the record becomes the top of
      # the task's chain.
      #: () -> void
      def clear_slots
        # A required parameter's slot gets the argument directly from argv
        # after the arity check (`bind_method`). Nothing between can start
        # a collection, so the slot needs no nil first.
        skip = direct_params.map { |name| slot_of(name) }
        (0...@nvalues).each { |i| @f.store(@qnil, @rec, value_offset(i)) unless skip.include?(i) }
        @f.store(@rec, @task_addr, off(@task, "top"))
        unused_block if @blocks == @l.const("BLOCKS_UNUSED")
      end

      # The Env of a scope whose locals a block or a binding reads, in the
      # record's first slot. The program's toplevel gives it to
      # TOPLEVEL_BINDING.
      #: () -> void
      def make_env
        parent = @kind == :block ? proc_field("env") : @qnil
        @env = if @kind == :eval then @f.args[2]
               elsif stack_env? then env_image(parent)
               else kernel("zr_env_new", parent, imm(@locals.size), @f.symbol_value(@f.symbol(locals_table)))
               end
        @f.store(@env, @rec, value_offset(0))
        kernel("zr_toplevel_binding", @env, @self, @cref, @f.symbol_value(@f.symbol(@meta))) if @kind == :main && !@l.internal?
      end

      # A method's or a block's Env starts in its record: an REnv image
      # whose slots are the record's local slots (1 up to the count). It
      # has the stack flag and is already marked, so the collector reads
      # nothing through it. The first object that keeps the scope moves it
      # to a cell (`zr_env_escape`, lib/zr/runtime/kernel/proc.rb) and points the
      # image's `slots` to the cell's slots. Every read and write loads
      # `slots` first.
      #: () -> bool
      def stack_env? = @has_env && %i[def block].include?(@kind)

      # FrameMeta `blocks` for this scope: only a program's method has
      # one. A method named initialize counts as one that uses its block,
      # as in CRuby.
      #: () -> Integer
      def block_use
        d = @def
        return @l.const("BLOCKS_UNKNOWN") unless @kind == :def && d.is_a?(Hir::Def) && !@l.internal? && !hidden_def?

        used = d.name == :initialize || d.params.block || uses_block?(d.body) || [*d.params.optional, *d.params.keywords].any? { |_, v| uses_block?(v) }
        @l.const(used ? "BLOCKS_USED" : "BLOCKS_UNUSED")
      end

      # Whether code of this method, its blocks included, uses the method's
      # block: a `yield`, `defined?(yield)`, or a `super` that passes it on
      # because it gives no block of its own (a literal or `&value`).
      #: (untyped node) -> bool
      def uses_block?(node)
        case node
        when Hir::Yield then true
        when Hir::ZSuper, Hir::Super then node.block.nil? || Hir.any_child?(node) { |c| uses_block?(c) }
        when Hir::Defined then node.kind == :yield
        when Hir::Def, Hir::ClassDef, Hir::ModuleDef, Hir::SingletonClassDef then false
        when Hir::Node, Array then Hir.any_child?(node) { |c| uses_block?(c) }
        else false
        end
      end

      # A method that does not use its block gets one: the kernel warns
      # once, as vm_callee_setup_arg does.
      #: () -> void
      def unused_block
        some = @f.cold(@f.label)
        done = @f.label
        @f.brif(@f.icmp("ne", @blk, @qnil), some, done)
        switch(some)
        kernel("zr_unused_block", @rec)
        @f.jump(done)
        switch(done)
      end

      #: (String parent) -> String
      def env_image(parent)
        env = @f.stack_addr(@f.slot(@env_layout.size))
        basic = @l.layout("RBasic")
        @f.store(imm(%w[T_ENV FL_ALLOCATED FL_STACK].sum { |c| @l.const(c) }), env, off(basic, "flags"))
        @f.store(@qnil, env, off(basic, "klass"))
        fields = {
          "parent" => parent, "slots" => @f.iadd(@rec, imm(value_offset(1))), "nslots" => imm(@locals.size),
          "names" => @f.symbol_value(@f.symbol(locals_table)), "cell" => @qnil, "home" => @rec
        }
        fields.each { |name, v| @f.store(v, env, off(@env_layout, name)) }
        env
      end

      # Raises SystemStackError if the record is below the task's stack
      # limit. Nothing is linked yet, so the function returns at once.
      #: () -> void
      def stack_check
        limit = @f.fetch("i64", @task_addr, off(@task, "stack_limit"))
        over = @f.cold(@f.label)
        ok = @f.label
        @f.brif(@f.icmp("ult", @rec, limit), over, ok)
        switch(over)
        @f.ret(kernel("zr_stack_overflow"))
        switch(ok)
      end

      # The landing block: a pending unwind leaves the function, unless
      # it is a `return` from a block of this method. Then this function
      # returns its value.
      #: () -> void
      def land
        # `lower` calls this only when the landing block exists:
        # @type ivar @landing: String
        switch(@landing, open: true)
        # A block frame also catches one: an unwind whose home is this
        # frame belongs to it. This occurs when the block is a lambda and
        # a block inside it, or in a class body inside it, returned.
        if %i[def main top eval block].include?(@kind) && (@has_env || Hir::Locals.body_holds_block?(@body))
          take(kernel("zr_catch_return", @rec))
        end
        # A `return` in an eval straight in a file's toplevel ends the file.
        take(kernel("zr_catch_return_here")) if ((d = @def).is_a?(Hir::Def) && d.evals) || %i[main top].include?(@kind)
        leave(qundef, unwinding: true)
      end

      # Returns the value if the catch that the landing block just ran
      # took the unwind. Otherwise the landing block continues.
      #: (String caught) -> void
      def take(caught)
        done = @f.label
        none = @f.label
        @f.brif(@f.icmp("eq", caught, qundef), none, done)
        switch(done)
        leave(caught)
        switch(none)
      end

      # A parameter's default runs in the prologue, and stages as the body does.
      #: () -> Array[Hir::node?]
      def default_expressions
        return Hir::Locals::NONE unless %i[def block].include?(@kind)

        own_params.defaults
      end

      # The record slots for the prologue: one for a method's keyword
      # Hash, one for the Array that a block spreads over its parameters,
      # and one for each level of a destructuring parameter.
      #: () -> Integer
      def prologue_slots
        return 0 unless %i[def block].include?(@kind)

        p = own_params
        nested = (p.required + p.post).filter_map { |t| Scope.targets(t) if t.is_a?(Hir::MultiTarget) }.max || 0
        spread = @kind == :block && p.spread? ? 1 : 0
        # A forwarding def keeps three words (`bind_forwarding`).
        (keywords?(p) ? 1 : 0) + spread + nested + (@kind == :def && forwards?(p) ? 2 : 0)
      end

      # The scope returns `value`. It fires its closing event first,
      # unless it never opened (an arity error leaves before the event).
      #: (String value, ?unwinding: bool, ?opened: bool, ?line: Integer?) -> void
      def leave(value, unwinding: false, opened: true, line: nil)
        value = trace_close(value, unwinding, line) if opened
        @f.store(@prev, @task_addr, off(@task, "top"), region: :task)
        @f.ret(value)
      end

      # A call's result, after the test for a pending unwind: `undef`
      # goes to the landing block.
      #: (String value) -> String
      def checked(value)
        go = @f.label
        @f.brif(@f.icmp("eq", value, qundef), landing, go)
        switch(go)
        value
      end

      # Continue in `block`. The record's line is unknown again, because
      # more than one path can arrive.
      #: (String block, ?open: bool) -> void
      def switch(block, open: false)
        @f.switch(block, open: open)
        @line = nil
      end

      # A frame's line word holds the line in its low 32 bits, which an
      # eval with a negative first line makes negative (zr_frame_line).
      LINE_MASK = 0xffffffff

      # The line a backtrace reports for what runs next.
      #: (Integer line, ?Integer node_id) -> void
      def at_line(line, node_id = 0)
        # An inlined body's lines are its def's, and nothing in a copy
        # raises or polls. So the record keeps the caller's line.
        return if @inline

        word = (line & LINE_MASK) | (node_id << 32)
        @rescue_rows[node_id] ||= @rescue_lines.reverse if node_id != 0 && !@rescue_lines.empty? && own_code?
        return if word == @line

        @line = word
        @f.store(imm(word), @line_rec || @rec, off(@frame, "line"))
      end

      # Whether this is the program's code, not the core's or eval support's,
      # which CRuby writes in C: only its rescue clauses take a level of a
      # caller list (Lower#rescues_table).
      #: () -> bool
      def own_code? = !@l.internal? && !@l.support?

      # The same for `node`, with the id of the prism node it came from in
      # the word's high half, which node_id_for_backtrace_location reads.
      #: (Hir::node node) -> void
      def at_node(node)
        at_line(node.line, @l.node_id(node))
      end

      # The address of the kernel's static word `name`, found once per
      # function.
      #: (String name) -> String
      def static(name)
        @f.symbol_addr(@f.symbol("zr_static_#{name}"))
      end

      # The address of a new cell for one site's cache: `count` of the
      # kernel's `layout` (lib/zr/runtime/kernel/cache.rb).
      #: (String prefix, String layout, ?Integer count) -> String
      def cache(prefix, layout, count = 1)
        @f.symbol_value(@f.symbol(@l.cache_cell(prefix, @l.layout(layout).size * count)))
      end

      # The same for the site `node`, with one cell however many times the
      # node is lowered. Its def's function and every inlined copy
      # (`Inline`) share it.
      #: (Hir::node node, String prefix, String layout, ?Integer count) -> String
      def site_cache(node, prefix, layout, count = 1)
        @f.symbol_value(@f.symbol(@l.site_cell(node, prefix, @l.layout(layout).size * count)))
      end

      # `@name` and `@name = v` at their sites. The site's cell `ic`
      # guesses the entry in self's ivar table. If the guess contains `id`,
      # this returns the entry in a new block. Else it branches to `slow`,
      # the kernel's read or write, which sets the guess
      # (lib/zr/runtime/kernel/cache.rb). The inline path accepts a plain object,
      # class or module while no ractor has started (GATE_RACTOR; the
      # kernel applies the ractor isolation rule), and neither frozen nor
      # shareable (FL_SHAREABLE) when `writing`.
      #: (String ic, Symbol ivar, String slow, writing: bool) ?{ (String, String) -> void } -> String
      def guessed_ivar_row(ic, ivar, slow, writing:)
        table = @l.layout("IvTab")
        entry = @l.layout("IvEntry")
        plain = @f.label
        indexed = @f.label
        hit = @f.label
        pointer = @f.band(@f.icmp("eq", @f.band(@self, imm(7)), imm(0)), @f.icmp("ugt", @self, @qnil))
        @f.brif(@f.band(pointer, gate_test(["GATE_RACTOR"])), plain, slow)
        switch(plain)
        t = own_ivar_table(slow, writing)
        i = @f.fetch("i64", ic, off(@l.layout("IvarCache"), "index"))
        len = @f.fetch("i64", t, off(table, "len"))
        if block_given?
          # A write whose guess is the entry after the last one of a plain
          # object's table, with a free entry: the first assignment in an
          # `initialize`. The block appends it if the table's names show
          # that no entry contains the name (a site that two classes share
          # can guess past the end of a table that contains it).
          past = @f.label
          room = @f.label
          append = @f.label
          @f.brif(@f.icmp("ult", i, len), indexed, past)
          switch(past)
          in_cell = @f.icmp("eq", t, @f.iadd(@self, imm(off(@l.layout("RObject"), "iv"))))
          @f.brif(@f.band(@f.icmp("eq", i, len), in_cell), room, slow)
          switch(room)
          spare = @f.icmp("ult", len, @f.fetch("i64", t, off(table, "cap")))
          unnamed = @f.icmp("eq", @f.band(@f.fetch("i64", t, off(table, "names")), sym_bit(ivar)), imm(0))
          @f.brif(@f.band(spare, unnamed), append, slow)
          switch(append)
          yield t, len
        else
          @f.brif(@f.icmp("ult", i, len), indexed, slow)
        end
        switch(indexed)
        row = @f.iadd(@f.fetch("i64", t, off(table, "rows")), @f.ishl(i, imm(Math.log2(entry.size).to_i)))
        @f.brif(@f.icmp("eq", @f.fetch("i64", row, off(entry, "id")), sym_word(ivar)), hit, slow)
        switch(hit)
        row
      end

      # The collector's write barrier, for a site that stored `v` into
      # `owner` without the kernel: an entry of self's ivar table, or an
      # element of an Array.
      #
      # A minor collection starts from the roots and the remembered set,
      # and stops at each object that is already marked. So an old object
      # that gets a reference to a young one must be remembered, or the
      # young one is swept while still in use.
      #
      # This emits the fast half of `zr_write_barrier`: self is old, and
      # `v` is a cell, not an immediate. The kernel's function does the
      # rest, only when both are true. A store of a Fixnum, nil, true,
      # false or a Symbol never gets there.
      #
      # `owner` is a cell in an arena, so its address gives the location
      # of its age bit. For an ivar, `owner` is self: a plain object, a
      # class or a module (`own_ivar_table` sends all other kinds, and a
      # Proc or Env on the machine stack, to the kernel). For an element,
      # it is the receiver, which the site already found to be an Array.
      #: (String owner, String v) -> void
      def cell_barrier(owner, v)
        return if immediate?(v)

        head = @l.layout("ArenaHead")
        marks = @l.const("MARK_BYTES")
        arena = @f.band(owner, imm(~(@l.const("ARENA_BYTES") - 1)))
        first = @f.iadd(arena, imm(@l.const("ARENA_HEAD") + (marks * @l.const("ARENA_MAPS"))))
        index = @f.ushr(@f.isub(owner, first), @f.fetch("i64", arena, off(head, "shift")))
        at = @f.iadd(@f.iadd(arena, imm(@l.const("ARENA_HEAD") + marks)), @f.ishl(@f.ushr(index, imm(6)), imm(3)))
        aged = @f.icmp("ne", @f.band(@f.fetch("i64", at, 0), @f.ishl(imm(1), @f.band(index, imm(63)))), imm(0))
        cell = @f.band(@f.icmp("eq", @f.band(v, imm(7)), imm(0)), @f.icmp("ugt", v, @qnil))
        remember = @f.label
        done = @f.label
        @f.brif(@f.band(aged, cell), remember, done)
        switch(remember)
        kernel("zr_write_barrier", owner, v)
        @f.jump(done)
        switch(done)
      end

      #: (String v) -> void
      def ivar_barrier(v) = cell_barrier(@self, v)

      # Whether the compiler knows that `v` is an immediate, so the
      # barrier's test fails. Most values that a program stores into a
      # local, an ivar or an Array are literals, and every such literal
      # goes through `imm`: a Fixnum, a flonum, a Symbol, nil, true and
      # false.
      #: (String v) -> bool
      def immediate?(v)
        word = @f.iconst_of(v)
        !word.nil? && @l.immediate?(word)
      end

      # Self's own ivar table: in its cell for a plain object, in its
      # extension for a class or module. Branches to `slow` for all other
      # kinds, or for a frozen or shareable object when `writing`.
      #: (String slow, bool writing) -> String
      def own_ivar_table(slow, writing)
        object = @f.label
        other = @f.label
        classy = @f.label
        found, (t,) = @f.block(["i64"]) #: [String, [String]]
        mask = @l.const("T_MASK") | (writing ? @l.const("FL_FREEZE") | @l.const("FL_SHAREABLE") : 0)
        kind = @f.band(@f.fetch("i64", @self, off(@l.layout("RBasic"), "flags")), imm(mask))
        @f.brif(@f.icmp("eq", kind, imm(@l.const("T_OBJECT"))), object, other)
        switch(object)
        @f.jump(found, [@f.iadd(@self, imm(off(@l.layout("RObject"), "iv")))])
        switch(other)
        @f.brif(@f.bor(@f.icmp("eq", kind, imm(@l.const("T_CLASS"))), @f.icmp("eq", kind, imm(@l.const("T_MODULE")))), classy, slow)
        switch(classy)
        ext = @f.fetch("i64", @self, off(@l.layout("RClass"), "ext"))
        @f.jump(found, [@f.iadd(ext, imm(off(@l.layout("ClassExt"), "iv")))])
        switch(found)
        t
      end

      # The Env `depth` scopes up: this scope's own, or one from the
      # Proc's chain, walked inline with one load for each parent.
      #: (Integer depth) -> String
      def env_at(depth)
        env, up = @has_env ? [@env, depth] : [proc_field("env"), depth - 1]
        up.times { env = @f.fetch("i64", env, off(@env_layout, "parent")) }
        env
      end

      # Slot `i` of the Env `depth` scopes up is a load of the slots and a
      # load or store at the slot, inline. Every local of a scope that
      # contains a block is there (lib/zr/runtime/kernel/proc.rb).
      #: (Integer i, Integer depth, ?Symbol? name) -> String
      def read_local(i, depth, name = nil)
        if @inline_scope
          return @f.fetch("i64", @rec, value_offset(i)) if depth.zero?

          depth -= 1
        end
        capture(name, depth, write: false)
        return @f.fetch("i64", @rec, value_offset(i)) if depth.zero? && !@has_env
        return kernel("zr_flip_flop_get", env_at(depth), imm(i)) if depth.positive? && Hir.flip_flop?(name)

        @f.fetch("i64", @f.fetch("i64", env_at(depth), off(@env_layout, "slots")), 8 * i)
      end

      #: (Integer i, Integer depth, String v, ?Symbol? name) -> String
      def write_local(i, depth, v, name = nil)
        if @inline_scope
          if depth.zero?
            @f.store(v, @rec, value_offset(i))
            return v
          end
          depth -= 1
        end
        capture(name, depth, write: true)
        if depth.zero? && !@has_env
          @f.store(v, @rec, value_offset(i))
        elsif depth.positive? && Hir.flip_flop?(name)
          kernel("zr_flip_flop_set", env_at(depth), imm(i), v)
        else
          env = env_at(depth)
          @f.store(v, @f.fetch("i64", env, off(@env_layout, "slots")), 8 * i)
          env_barrier(env, v)
        end
        v
      end

      # The collector's write barrier, for a scope that wrote an outer
      # local. An Env that escaped to the heap lives longer than its frame,
      # so a store into its slots is a store into a cell. An Env still on
      # the machine stack has its slots in the frame, which each collection
      # reads as a root. The kernel's barrier skips it by its FL_STACK.
      #
      # Use `zr_env_barrier`, not `zr_write_barrier`: `env` here is the
      # frame's image if the scope has one, and after the scope escapes,
      # the image's slots are the cell's. The barrier must get the cell.
      #
      # This emits the test that `v` is a cell, not an immediate. A store
      # of a Fixnum, nil, true, false or a Symbol fails it. The kernel's
      # function does the rest.
      #: (String env, String v) -> void
      def env_barrier(env, v)
        return if immediate?(v)

        remember = @f.label
        done = @f.label
        @f.brif(@f.band(@f.icmp("eq", @f.band(v, imm(7)), imm(0)), @f.icmp("ugt", v, @qnil)), remember, done)
        switch(remember)
        kernel("zr_env_barrier", env, v)
        @f.jump(done)
        switch(done)
      end

      # Records a capture: a local of an outer scope that this scope reads
      # or writes. A Ractor refuses a block with captures and gives their
      # names, so every scope between the two records it (a block can see
      # past the block that contains it).
      #: (Symbol? name, Integer depth, write: bool) -> void
      def capture(name, depth, write:)
        return if name.nil? || depth.zero?

        @captures[name] ||= depth
        @writes << name if write && !@writes.include?(name)
        @outer&.__send__(:capture, name, depth - 1, write: write)
      end

      # The twin of a define_method body: once a ractor started, a call
      # checks that the ractor that defined the method runs it, or that
      # its Proc is shareable (zr_bmethod_ractor_check).
      #: () -> void
      def ractor_bmethod_check
        check = @f.label
        go = @f.label
        @f.brif(gate_test(["GATE_RACTOR"]), go, check)
        switch(check)
        checked(kernel("zr_bmethod_ractor_check", @proc))
        @f.jump(go)
        switch(go)
      end

      # `[name, written, rebound]` for each capture of this scope: whether
      # it writes the local, and whether the owner scope binds it more
      # than once. `Ractor.shareable_proc` refuses a block for either.
      #: () -> Array[[Symbol, bool, bool]]
      def capture_rows
        @captures.map do |name, depth|
          home = self #: Function | Outer
          depth.times { home = home.outer || raise(ArgumentError, "#{name} is a capture past the outermost scope") }
          [name, @writes.include?(name), home.bindings[name] > 1]
        end
      end

      # The binding count of each local of this scope: one for a parameter,
      # and one for each assignment to it here or in an inner block, however
      # often it runs. Ruby counts a local that "may be reassigned" this
      # way: `x = 1` in a loop is one binding, `x = 1; x = 2` is two.
      #: () -> Hash[Symbol, Integer]
      def bindings
        @bindings ||= begin
          counts = Hir::Locals.assignments(@body)
          params = %i[def block].include?(@kind) ? own_params : nil
          params&.names&.each { |name| counts[name] += 1 }
          counts
        end
      end
      protected :bindings

      # Evaluates `nodes` into new record slots, and reserves `extra` more
      # after them. The block gets the address and index of the first slot.
      # The slots are free again after the block. `evaluate` lowers a node
      # when `expr` is not correct for this caller: string interpolation
      # uses shared frozen Strings for its literal parts, because the
      # program never gets them.
      # A `nodes` entry is a node, or an IR value for an `evaluate` that
      # returns it as it is.
      #: [T] (Array[untyped] nodes, ?Integer extra, ?evaluate: (^(untyped) -> String)?) { (String, Integer) -> T } -> T
      def staged(nodes, extra = 0, evaluate: nil)
        base = reserve(nodes.size + extra)
        nodes.each_with_index { |n, i| @f.store(evaluate ? evaluate.call(n) : expr(n), @rec, value_offset(base + i)) }
        result = yield(@f.iadd(@rec, imm(value_offset(base))), base)
        release(base)
        result
      end

      # Frees the slots from `base` up, and clears them so the collector
      # keeps nothing alive through them.
      #: (Integer base) -> void
      def release(base)
        (base...@sp).each { |i| @f.store(@qnil, @rec, value_offset(i)) } unless @f.terminated?
        @sp = base
      end

      # A call into the kernel, typed from the def's own signature. The
      # result is the call's value, or nil for a def with no result: the
      # kernel description decides, so the type is untyped.
      #: (String name, *String args) -> untyped
      def kernel(name, *args)
        d = @l.kernel_def(name)
        # A parameter is never Void, so its IR type is never nil.
        params = d.params.map do |_, type|
          Machine::TYPES.fetch(type) #: String
        end
        ret = Machine::TYPES.fetch(d.ret)
        raise ArgumentError, "#{name} takes #{params.size} arguments, not #{args.size}" if params.size != args.size

        fn = @f.callee(name, params, ret, effects: d.effects || IR::Effects::ALL)
        ret ? @f.call_val(fn, args) : @f.call(fn, args)
      end

      #: (Integer n) -> String
      def imm(n)
        @f.iconst("i64", n)
      end

      #: () -> String
      def qundef
        imm(@l.const("QUNDEF"))
      end

      # The program's id for `name`, as a value. A fixed id (a name that
      # the runtime already uses) is an immediate. Every other name is a
      # word in this unit's pool that the link fills, so the unit's code
      # does not depend on the compile order.
      #: (Symbol name) -> String
      def sym_word(name) = pooled(:symid, name) { |id| imm(id) }

      # `name` as a Symbol Value.
      #: (Symbol name) -> String
      def sym_value(name) = pooled(:symval, name) { |id| imm(Lower.symbol_value(id, @l.const("SYMBOL_TAG"))) }

      # The bit in an ivar table's `names` for `name`
      # (lib/zr/runtime/kernel/object.rb, zr_ivtab_name_bit).
      #: (Symbol name) -> String
      def sym_bit(name) = pooled(:symbit, name) { |id| imm(Lower.ivar_name_bit(id)) }

      # This literal site's slot in the run-time table of literal objects.
      # It is a word that the link numbers, as for a symbol id, so a unit
      # contains no counter that the whole program shares.
      #: () -> String
      def site_word
        row = @l.pool_site or return imm(@l.literal_index)

        @f.hoisted_fetch("i64", @f.symbol_addr(@f.symbol(row.first)), row.last)
      end

      #: (Obj::reloc_kind kind, Symbol name) { (Integer) -> String } -> String
      def pooled(kind, name)
        id = @l.fixed_id(name)
        return yield(id) if id

        data, at = @l.pool_word(kind, name)
        @f.hoisted_fetch("i64", @f.symbol_addr(@f.symbol(data)), at)
      end

      #: (String name) -> String
      def proc_field(name)
        @f.fetch("i64", @proc, off(@proc_layout, name))
      end

      # This frame's serial, set now if it has none. A block descriptor
      # contains it, so a later frame at the same address is different
      # from this one (`zr_frame_live`).
      #: () -> String
      def frame_serial
        have = @f.fetch("i64", @rec, off(@frame, "serial"))
        give = @f.label
        keep = @f.label
        merge, (serial,) = @f.block(["i64"]) #: [String, [String]]
        @f.brif(@f.icmp("eq", have, imm(0)), give, keep)
        switch(keep)
        @f.jump(merge, [have])
        switch(give)
        @f.jump(merge, [kernel("zr_frame_serial", @rec)])
        switch(merge)
        serial
      end

      # In a method: a field of the method entry that it was called through.
      #: (String name) -> String
      def entry_field(name)
        @f.fetch("i64", arg_entry, off(@l.layout("MEntry"), name))
      end

      # A twin's cref: the one that its entry keeps in its `ivar` word, if
      # it is the cref of this entry, else the kernel's
      # (`zr_bmethod_cref`, which makes it at the first call).
      #: () -> String
      def twin_cref
        kept = entry_field("ivar")
        check = @f.label
        hit = @f.label
        miss = @f.cold(@f.label)
        merge, (cref,) = @f.block(["i64"]) #: [String, [String]]
        @f.brif(@f.icmp("eq", kept, imm(0)), miss, check)
        switch(check)
        @f.brif(@f.icmp("eq", @f.fetch("i64", kept, off(@cref_layout, "entry")), arg_entry), hit, miss)
        switch(hit)
        @f.jump(merge, [kept])
        switch(miss)
        @f.jump(merge, [kernel("zr_bmethod_cref", arg_entry)])
        switch(merge)
        cref
      end

      # In a block function: whether this Proc is a lambda. A twin is
      # always one, as `zr_bmethod_fn` makes the body's copy a lambda.
      #: () -> String
      def lambda?
        @f.icmp("ne", @twin_of ? imm(1) : proc_field("lambda"), imm(0))
      end

      # In a block function: `return`, `break` and `next` leave a lambda
      # with `v`. For a plain block, this runs the given Ruby block.
      #: (String v) { () -> void } -> void
      def unless_lambda(v)
        plain = @f.label
        own = @f.label
        @f.brif(lambda?, own, plain)
        switch(own)
        leave(through_ensures(v))
        switch(plain)
        yield
      end

      #: (Machine::Layout layout, String field) -> Integer
      def off(layout, field)
        layout.fields.fetch(field).first
      end

      #: (String name) -> String
      def global(name)
        @f.fetch("i64", static("globals"), 8 * @l.const(name))
      end

      # The innermost class of the cref: where a def or a constant goes.
      #: () -> String
      def cref_class
        kernel("zr_cref_klass", @cref)
      end

      #: (Integer i) -> Integer
      def value_offset(i)
        @frame.size + (8 * i)
      end
    end
  end
end
