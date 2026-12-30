# frozen_string_literal: true

module Zr
  class Lower
    class Function
      # Method calls: the receiver and arguments staged in the record, the
      # dispatch, the block-passing form, and the inline fixnum operators.
      # @rbs module-self: Function
      module Sends
        # The ivars that every file of Sends reads:
        # @rbs @blk: String
        # @rbs @cref: String
        # @rbs @def: Hir::owner?
        # @rbs @env: String
        # @rbs @f: IR::Function
        # @rbs @funcalls: Hash[Hir::Send, bool]?
        # @rbs @lent: Hash[Hir::HashLit, Hir::Send | Hir::Super | Hir::Yield]?
        # @rbs @key_sites: Hash[Hir::node?, String]?
        # @rbs @key_slots: Hash[Hir::node?, Integer]?
        # @rbs @forward_at: Integer?
        # @rbs @forwarding: bool?
        # @rbs @kind: Function::kind
        # @rbs @l: Lower
        # @rbs @locals: Array[Symbol]
        # @rbs @loops: Array[Loop]
        # @rbs @name: String
        # @rbs @native_each: bool?
        # @rbs @native_operators: bool?
        # @rbs @sends_all: bool?
        # @rbs @proc_layout: Machine::Layout
        # @rbs @qnil: String
        # @rbs @rec: String
        # @rbs @self: String
        # @rbs @sites: Integer
        # @rbs @sp: Integer
        # @rbs @task: Machine::Layout
        # @rbs @task_addr: String

        # The operators with an inline fixnum fast path, and their gates.
        OPS = {
          :+ => "GATE_PLUS", :- => "GATE_MINUS", :* => "GATE_MUL", :/ => "GATE_DIV", :% => "GATE_MOD",
          :< => "GATE_LT", :<= => "GATE_LE", :> => "GATE_GT", :>= => "GATE_GE", :== => "GATE_EQ", :!= => "GATE_NE",
          :& => "GATE_AND", :| => "GATE_OR", :^ => "GATE_XOR", :>> => "GATE_SHR"
        }.freeze #: Hash[Symbol, String]
        # The comparison operators among them, as the IR's signed
        # conditions on the tagged words.
        RELATIONS = { :< => "slt", :<= => "sle", :> => "sgt", :>= => "sge", :== => "eq", :!= => "ne" }.freeze #: Hash[Symbol, String]

        # What a site can do in place of a call, by the kernel's name for the
        # cell's form (lib/zr/runtime/kernel/cache.rb): an accessor's body, or one of
        # the core's type checks. The two accessors read and write a cell's
        # table, so their receiver must be a cell. The type checks accept any
        # receiver.
        FORMS = {
          reader: "FORM_READER", writer: "FORM_WRITER", is_a: "FORM_IS_A", instance_of: "FORM_INSTANCE_OF",
          nil_p: "FORM_NIL_P", frozen_p: "FORM_FROZEN_P", ary_length: "FORM_ARY_LENGTH", mod_eqq: "FORM_MOD_EQQ",
          eq: "FORM_EQ", ne: "FORM_NE", eqq: "FORM_EQQ", given: "FORM_GIVEN"
        }.freeze #: Hash[Symbol, String]
        # The forms that read or write one value of the receiver.
        ACCESSOR_FORMS = %i[reader writer].freeze #: Array[Symbol]
        # The zero-argument checks that a site handles by name. `nil?`,
        # `frozen?` and `block_given?` cannot be attribute names, so the site
        # does not test for a reader.
        QUESTIONS = {
          nil?: [:nil_p], frozen?: [:frozen_p], block_given?: [:given], size: %i[ary_length reader], length: %i[ary_length reader]
        }.freeze #: Hash[Symbol, Array[Symbol]]
        # The one-argument checks. `case` sends `===` for each `when`, and
        # Module#=== does the class tests of a `case` on objects. `==`,
        # `equal?` and `!=` are identity tests if the cell has BasicObject's.
        ARGUED = {
          is_a?: [:is_a], kind_of?: [:is_a], instance_of?: [:instance_of], "===": %i[mod_eqq eqq],
          "==": [:eq], equal?: [:eq], "!=": [:ne]
        }.freeze #: Hash[Symbol, Array[Symbol]]
        # The type checks that a site handles before its cell, while no
        # class has defined the name (lib/zr/runtime/kernel/integer.rb).
        QUESTION_GATES = { is_a?: "GATE_IS_A", kind_of?: "GATE_IS_A", instance_of?: "GATE_INSTANCE_OF" }.freeze #: Hash[Symbol, String]

        # The kernel entry of each operator and named call with a core
        # fast path, and the classes that it handles. The named calls are
        # in `Hir::Build::OPT_CALLS`, which marks the call.
        OPT_ENTRIES = {
          :[] => ["zr_opt_aref", %w[G_ARRAY G_HASH]], :[]= => ["zr_opt_aset", %w[G_ARRAY G_HASH]], :<< => ["zr_opt_ltlt", %w[G_ARRAY G_STRING]],
          getbyte: ["zr_opt_getbyte", %w[G_STRING]], setbyte: ["zr_opt_setbyte", %w[G_STRING]],
          push: ["zr_opt_push", %w[G_ARRAY]], pop: ["zr_opt_pop", %w[G_ARRAY]], shift: ["zr_opt_shift", %w[G_ARRAY]],
          empty?: ["zr_opt_empty_p", %w[G_ARRAY]]
        }.freeze #: Hash[Symbol, [String, Array[String]]]
        # `Math.f(x)` that a site calls directly while GATE_MATH is clear:
        # the number of each function in zr_math_call (sqrt has its own).
        MATH_CALLS = { sqrt: 0, cbrt: 1, sin: 2, cos: 3, tan: 4, atan: 5, exp: 6 }.freeze #: Hash[Symbol, Integer]
        # The unary Integer calls with an inline fixnum fast path, and
        # their gates.
        UNARY = { succ: "GATE_SUCC", :-@ => "GATE_UMINUS" }.freeze #: Hash[Symbol, String]
        # A call with more arguments than this checks that ruby's VM stack
        # would hold them (zr_vm_stack_args). The least VM stack that ruby
        # takes holds 2,048 words.
        MANY_ARGS = 1_024
        # The unary calls with a flonum path as well, and Float's gates.
        FLOAT_UNARY = { :-@ => "GATE_FLO_UMINUS" }.freeze #: Hash[Symbol, String]
        # The operators with a flonum path: the f64 instruction or the
        # fcmp condition, and the gate of Float's method.
        FLOAT_OPS = {
          :+ => [:fadd, "GATE_FLO_PLUS"], :- => [:fsub, "GATE_FLO_MINUS"], :* => [:fmul, "GATE_FLO_MUL"], :/ => [:fdiv, "GATE_FLO_DIV"],
          :< => ["lt", "GATE_FLO_LT"], :<= => ["le", "GATE_FLO_LE"], :> => ["gt", "GATE_FLO_GT"], :>= => ["ge", "GATE_FLO_GE"],
          :== => ["eq", "GATE_FLO_EQ"]
        }.freeze #: Hash[Symbol, [IR::op | String, String]]
        # The names that CRuby's C sends by name, even to instances of its
        # own classes, so a method that a program defines is called: the
        # conversions, equality, hashing and ordering, iteration, the object
        # protocol and its hooks, and error reporting. Any other send by the
        # core library goes to the core library's own method where the object
        # has one, as a C call goes to a C function
        # (lib/zr/runtime/kernel/send.rb, SEND_CORE).
        PROTOCOL = Set.new(%i[
          initialize initialize_copy initialize_dup initialize_clone
          to_s inspect to_str to_proc to_ary to_a to_hash to_h to_int to_i to_f to_r to_c to_path to_io to_regexp
          == != eql? hash <=> === =~ ! coerce
          call write warn default
          respond_to? respond_to_missing? method_missing
          method_added singleton_method_added method_removed singleton_method_removed method_undefined
          singleton_method_undefined inherited included extended prepended const_added const_missing
          marshal_dump marshal_load _dump _load pp
          exception message backtrace full_message detailed_message
        ]).freeze #: Set[Symbol]
        # The flag bit of a send in the core library (SEND_CORE).
        SEND_CORE = 8
        # The flag bit of a send under `using` (SEND_USING). Its cells
        # contain the result of the lookup with the site's refinements.
        SEND_USING = 16
        # The flag bit of any send from the core library's stand-ins for C
        # (SEND_INTERNAL).
        SEND_INTERNAL = 64
        # The flag bits of a site: with a fixed number of arguments, which it
        # gives in registers (SEND_COUNTED), and with an accessor's body
        # (SEND_PLACE). From bit SEND_FIRST on, the mode has the number of
        # the form that the site tests first, or 0 for the call.
        SEND_COUNTED = 128
        SEND_PLACE = 256
        # The flag bit of a send from eval support, whose own classes
        # answer it (SEND_REOPENED).
        SEND_REOPENED = 512
        SEND_FIRST = 10
        # The names that numeric code sends to a Float. Their sites find a
        # flonum's class inline. All other sites let the kernel read a
        # flonum's class, to keep the code small.
        FLONUM_NAMES = Set.new(OPS.keys + %i[
          ** -@ +@ <=> to_i to_f to_s to_r round floor ceil truncate abs divmod fdiv quo
          nan? finite? infinite? zero? positive? negative? coerce
        ]).freeze #: Set[Symbol]
        # The public methods of an Integer. The site of any other name tests
        # first for a cell, and lets the kernel read a small Integer's class,
        # as it does for nil.
        INTEGER_NAMES = Set.new(OPS.keys + ARGUED.keys + %i[
          ! !~ ** +@ -@ << <=> [] ~ __id__ __send__ abs abs2 allbits? angle anybits? arg between? bit_count bit_length ceil ceildiv chr clamp
          class clone coerce conj conjugate define_singleton_method denominator digits display div divmod downto dup enum_for eql? even? extend
          fdiv finite? floor freeze frozen? gcd gcdlcm hash i imag imaginary infinite? inspect instance_eval instance_exec instance_variable_defined?
          instance_variable_get instance_variable_set instance_variables integer? itself lcm magnitude method methods modulo negative? next nil?
          nobits? nonzero? numerator object_id odd? ord phase polar positive? pow pred private_methods protected_methods public_method
          public_methods public_send quo rationalize real real? rect rectangular remainder remove_instance_variable respond_to? round send
          singleton_class singleton_method singleton_method_added singleton_methods size step succ tap then times to_c to_enum to_f to_i to_int to_r
          to_s truncate upto yield_self zero?
        ]).freeze #: Set[Symbol]

        private

        # The receiver and arguments go into record slots (a splat collects
        # them into one Array there), then keywords as a Hash that the task
        # flags, then the send.
        #: (Hir::Send node) -> String
        def call(node)
          @f.often = true if calls_itself?(node)
          return safe_call(node) if node.safe
          if (name = kernel_send(node))
            return call(funcall(node, name))
          end
          return primitive(node) if primitive?(node)
          return identity(node) if identity?(node)
          return ruby_bool(@f.icmp("ne", @blk, @qnil)) if given?(node)
          return forward_call(node) if @forward_at && Hir::Escape.forward_call?(node)

          return operated(node) if operator_site?(node) || root?(node)
          return keyed(node) if keyed?(node)

          recv_node = node.recv || Hir::SelfRef.new(node.line)
          args = node.args + keyword_args(node)
          if args.any?(Hir::Splat)
            staged([recv_node], 2) do |slots, base|
              # The arguments go in an Array of the spread stack, which
              # the call gives back when it returns (zr_spread_take).
              @f.store(kernel("zr_spread_mark"), @rec, value_offset(base + 2))
              ary = gather(args, base + 1, node, spread: true)
              # A write returns the value that it wrote (the last collected
              # element), not the writer's return value.
              r = if node.write
                    last = kernel("zr_ary_at", ary, @f.isub(array_len(ary), imm(1))) #: String
                    send_staged(node, @f.fetch("i64", slots), array_ptr(ary), array_len(ary))
                    last
                  else
                    send_staged(node, @f.fetch("i64", slots), array_ptr(ary), array_len(ary))
                  end
              kernel("zr_spread_give", @f.fetch("i64", @rec, value_offset(base + 2))) unless @f.terminated?
              r
            end
          else
            staged([recv_node, *args]) do |slots|
              checked(kernel("zr_vm_stack_args", imm(args.size + 1))) if args.size > MANY_ARGS
              r = send_staged(node, @f.fetch("i64", slots), @f.iadd(slots, imm(8)), imm(args.size))
              node.write ? @f.fetch("i64", slots, 8 * node.args.size) : r
            end
          end
        end

        # `f(x, ...)` in a forwarding def (`Params#forwards?`): the leading
        # arguments, then the def's own arguments after its leading
        # parameters, go on the spread stack; the keywords go as the def got
        # them, a Hash lent (`zr_kw_forward`), and the block as it is.
        #: (Hir::Send node) -> String
        def forward_call(node)
          recv_node = node.recv || Hir::SelfRef.new(node.line)
          staged([recv_node], 2) do |slots, base|
            @f.store(kernel("zr_spread_mark"), @rec, value_offset(base + 2))
            ary = gather(node.args[0...-1].to_a, base + 1, node, spread: true)
            argc, argv, kw = forwarded
            start = own_params.required.size
            kernel("zr_ary_push_words", ary, @f.iadd(argv, imm(8 * start)), @f.isub(argc, imm(start)))
            count = kernel("zr_kw_forward", array_len(ary), array_ptr(ary), kw)
            @forwarding = true
            r = send_staged(node, @f.fetch("i64", slots), array_ptr(ary), count)
            @forwarding = false
            kernel("zr_spread_give", @f.fetch("i64", @rec, value_offset(base + 2))) unless @f.terminated?
            r
          end
        end

        # `a.equal?(b)` in the core's stand-ins for C is CRuby's `a == b` on
        # two VALUEs: no send, whatever either object defines or undefines.
        # So is `a == b` and `a != b` where one side is nil, true, false or
        # a Symbol literal, as C compares a VALUE with Qnil or a sym_ name.
        # An implicit receiver is self.
        #: (Hir::Send node) -> bool
        def identity?(node)
          return false unless node.args.size == 1 && !node.args[0].is_a?(Hir::Splat)
          return false if node.block || node.kwargs || node.safe || node.write || !c_stand_in?

          recv = node.recv
          node.name == :equal? || (recv && %i[== !=].include?(node.name) && [recv, node.args[0]].any? { immediate_literal?(it) })
        end

        #: (Hir::node node) -> bool
        def immediate_literal?(node)
          node.is_a?(Hir::Literal) && (node.value.nil? || node.value == true || node.value == false || node.value.is_a?(Symbol))
        end

        #: (Hir::Send node) -> String
        def identity(node)
          staged([node.recv || Hir::SelfRef.new(node.line), node.args[0]]) do |_, base|
            same = @f.icmp(node.name == :!= ? "ne" : "eq", @f.fetch("i64", @rec, value_offset(base)), @f.fetch("i64", @rec, value_offset(base + 1)))
            @f.csel(same, imm(@l.const("QTRUE")), imm(@l.const("QFALSE")))
          end
        end

        # Whether the core asks for its own block, as C does with
        # rb_block_given_p. A program's `block_given?` is a call, which its
        # site answers (FORM_GIVEN).
        #: (Hir::Send node) -> bool
        def given?(node)
          node.name == :block_given? && node.recv.nil? && node.args.empty? && node.block.nil? && node.kwargs.nil? && c_stand_in?
        end

        # In the runtime's own Ruby, `recv.send(:name, ...)` is rb_funcall
        # in CRuby's C: a direct call of `name`, private permitted, and
        # never a class's own `send` (BasicSocket has one). `public_send` is
        # rb_funcallv_public, the same without a private method. The call
        # uses its own cell, with no send frame. The program's own method
        # answers it, whatever the name (`send_mode`).
        # This gives the name that the kernel send calls, or nil.
        #: (Hir::Send node) -> Symbol?
        def kernel_send(node)
          return unless @l.internal? && %i[send __send__ public_send].include?(node.name)

          first = node.args.first
          name = first.value if first.is_a?(Hir::Literal)
          name if name.is_a?(Symbol) && !%i[send __send__ public_send].include?(name)
        end

        # The call of `name` that a kernel send gives, marked with whether
        # it can call a private method, with any receiver (`send_mode`).
        #: (Hir::Send node, Symbol name) -> Hir::Send
        def funcall(node, name)
          named = node.dup.tap do |n|
            n.name = name
            n.args = node.args.drop(1)
          end
          any_receiver(named, private_too: node.name != :public_send)
        end

        # Marks `node`, so that it can call a private method with any
        # receiver (`send_mode`), or only a public one, as rb_funcall and
        # rb_funcallv_public do.
        #: (Hir::Send node, ?private_too: bool) -> Hir::Send
        def any_receiver(node, private_too: true)
          unless (funcalls = @funcalls)
            funcalls = {} #: Hash[Hir::Send, bool]
            @funcalls = funcalls.compare_by_identity
          end
          funcalls[node] = private_too
          node
        end

        # Whether `node` came from `funcall`. Such a call of an operator has
        # no fast path: those of the core ignore a program's own operator
        # (`native_operators?`), and rb_funcall calls it.
        #: (Hir::Send node) -> bool
        def funcall?(node) = @funcalls&.key?(node) || false

        # `recv&.name(args)`: nil if the receiver is nil, with the arguments
        # not evaluated; else the send.
        #: (Hir::Send node) -> String
        def safe_call(node)
          # `self&.x` is `self.x`: self is never nil, and the receiver stays
          # a literal self for the visibility rule. Coverage counts the
          # call, and never counts the nil branch.
          covers = node.covers
          if node.recv.is_a?(Hir::SelfRef)
            cover(covers.first.id) if covers
            return call(@l.noted(node.dup.tap { |n| n.safe = false }, node))
          end

          base = @sp
          slot = reserve(1)
          @f.store(expr(node.recv), @rec, value_offset(slot))
          plain = @l.noted(Hir::Send.of(Hir::Slot.new(slot, node.line), node.name, node.args, node.line,
                                        opt: node.opt, block: node.block, kwargs: node.kwargs, write: node.write, using: node.using), node)
          is_nil = @f.label
          go = @f.label
          merge, (result,) = @f.block(["i64"]) #: [String, [String]]
          @f.brif(@f.icmp("eq", @f.fetch("i64", @rec, value_offset(slot)), @qnil), is_nil, go)
          switch(is_nil)
          cover(covers.last.id) if covers
          @f.jump(merge, [@qnil])
          switch(go)
          cover(covers.first.id) if covers
          v = call(plain)
          @f.jump(merge, [v]) unless @f.terminated?
          switch(merge)
          release(base)
          result
        end

        # In the core library, `Primitive.zr_name(args)` calls the kernel
        # def directly with Values. A block literal is its last Value, a
        # Proc, and its `break` comes here as for a send.
        #: (Hir::Send node) -> bool
        def primitive?(node)
          recv = node.recv
          return false unless @l.internal? && recv.is_a?(Hir::ConstRead)

          recv.name == :Primitive && recv.scope.nil?
        end

        #: (Hir::Send node) -> String
        def primitive(node)
          return @qnil if node.name == :attr!
          return parameter_named(node) if node.name == :arg!
          return hidden_state(node) if hidden_state?(node)

          d = @l.kernel_def(node.name.to_s)
          given = node.args.size + (node.block ? 1 : 0)
          @l.refuse(node, "Primitive.#{node.name} takes #{d.params.size} arguments, not #{given}") if d.params.size != given
          @l.refuse(node, "Primitive.#{node.name} takes keywords") if node.kwargs
          @l.refuse(node, "Primitive.#{node.name} takes a block literal, not a block pass") if node.block.is_a?(Hir::BlockPass)
          d.params.each { |name, type| @l.refuse(node, "Primitive.#{node.name}'s #{name} is a #{type}, not a Value") unless type == "Value" }
          @l.refuse(node, "Primitive.#{node.name} answers a #{d.ret}, not a Value") unless d.ret == "Value"
          at_node(node)
          staged(node.args) do |_, base|
            args = node.args.each_index.map { |i| @f.fetch("i64", @rec, value_offset(base + i)) }
            literal = node.block
            if literal.is_a?(Hir::Block)
              site, block = make_block(literal)
              catching_break(site) { kernel(node.name.to_s, *args, block) }
            else
              checked(kernel(node.name.to_s, *args))
            end
          end
        end

        # `Primitive.arg!(:in)`: the parameter with that name. Ruby cannot
        # write it as a variable when the name is a keyword. CRuby's builtin
        # methods read it the same way.
        #: (Hir::Send node) -> String
        def parameter_named(node)
          arg = node.args.first
          name = arg.value if arg.is_a?(Hir::Literal)
          i = @locals.index(name) if name.is_a?(Symbol)
          return read_local(i, 0, name) if i && name.is_a?(Symbol)

          @l.refuse(node, "Primitive.arg! names #{name}, which is no parameter here")
        end

        #: (Hir::Send node) -> bool
        def explicit?(node)
          !(node.recv.nil? || node.recv.is_a?(Hir::SelfRef))
        end

        #: (Hir::Send node, String recv, String argv, String argc) -> String
        def send_staged(node, recv, argv, argc)
          note_eval_using(node) if eval_using?(node)
          if node.block && iterator_template?(node)
            iterate(node, recv, argv, argc)
          elsif node.block
            call_with_block(node, recv, argv, argc)
          elsif funcall?(node)
            dispatch(node, recv, argv, argc)
          elsif node.name == :<=> && node.args.size == 1 && fixed_args?(node) && !node.vcall && native_operators? && !traced?
            native_compare(node, recv, argv)
          elsif node.name == :between? && node.args.size == 2 && fixed_args?(node) && explicit?(node) && native_operators? && !traced?
            # The core library's range checks of its own integers, which C
            # writes as two comparisons.
            checked(kernel("zr_native_between", recv, argv))
          else
            dispatch(node, recv, argv, argc)
          end.tap { deactivate(node) }
        end

        # Whether the call passes exactly its written arguments: no keywords,
        # and no splat that spreads an Array into them.
        #: (Hir::Send node) -> bool
        def fixed_args?(node) = node.kwargs.nil? && !Scope.spread?(node.args)

        # The calls whose string runs under the refinements of the call
        # site, or whose Binding keeps them for an eval.
        EVAL_USING = %i[eval instance_eval class_eval module_eval binding].freeze
        SENDS = %i[send __send__ public_send].freeze

        # A call of one of EVAL_USING, by its name or through a `send`
        # whose name is not a literal of another method.
        #: (Hir::Send node) -> bool
        def eval_using?(node)
          return true if EVAL_USING.include?(node.name)
          return false unless SENDS.include?(node.name) && !node.args.empty?

          name = node.args.first
          !name.is_a?(Hir::Literal) || EVAL_USING.include?(name.value)
        end

        # Tells the eval or binding call the `using` entry in force here
        # (the entry plus one; 0 for none). Every such call writes it, so
        # no call reads one that an earlier site left.
        #: (Hir::Send node) -> void
        def note_eval_using(node)
          using = node.using
          @f.store(imm(using.is_a?(Integer) ? using + 1 : 0), @task_addr, off(@task, "eval_using"), region: :task)
        end

        # Pushes `parts` one at a time into an Array in the record slot
        # `slot`. A Splat spreads its value. Returns the Array. The frame
        # stands at the line of `at`, the call or the Array literal, while a
        # splat converts its value, as splatarray's node is.
        # With `spread`, the Array is the spread stack's (a call's).
        #: (Array[Hir::node?] parts, Integer slot, Hir::node at, ?spread: bool) -> String
        def gather(parts, slot, at, spread: false)
          @f.store(spread ? kernel("zr_spread_take") : kernel("zr_ary_new", imm(parts.size)), @rec, value_offset(slot))
          parts.each do |part|
            if part.is_a?(Hir::Splat)
              value = expr(part.value)
              # The build made the literal of `return 1, *b`, so it has no
              # node of its own.
              at_line(at.line, [at, part].map { |n| @l.node_id(n) }.find(&:nonzero?) || 0) unless @l.internal?
              checked(kernel("zr_ary_splat", @f.fetch("i64", @rec, value_offset(slot)), value))
            else
              kernel("zr_ary_push", @f.fetch("i64", @rec, value_offset(slot)), expr(part))
            end
          end
          @f.fetch("i64", @rec, value_offset(slot))
        end

        # A call's keywords as arguments. `k: v` pairs with plain Symbol
        # keys go as trailing values, with a static table of the keys that
        # the task gets just before the send. All other keywords go as one
        # Hash that the task flags (lib/zr/runtime/kernel/send.rb).
        #: (Hir::Send | Hir::Super | Hir::Yield node) -> Array[Hir::node?]
        def keyword_args(node)
          kwargs = node.kwargs
          return [] unless kwargs
          unless Scope.literal_keywords?(kwargs)
            # A lone `**h` is lent to the callee (`hash_literal`,
            # `keyword_argc`).
            if lent_keywords?(node)
              fresh = {} #: Hash[Hir::HashLit, Hir::Send | Hir::Super | Hir::Yield]
              (@lent ||= fresh.compare_by_identity)[kwargs] = node
            end
            return [kwargs]
          end

          kwargs.pairs.each_slice(2).map(&:last)
        end

        # Whether the call's keywords are a lone `**h` that it lends.
        #: (Hir::Send | Hir::Super | Hir::Yield node) -> bool
        def lent_keywords?(node)
          kwargs = node.kwargs
          !!(kwargs && kwargs.pairs.size == 2 && kwargs.pairs.first.is_a?(Hir::HashSplat))
        end

        # The count that the callee sees: a keywords Hash goes last and
        # flags the task. A splat's last element can be a ruby2_keywords
        # Hash.
        #: (Hir::Send | Hir::Super node, String argc, String argv) -> String
        def keyword_argc(node, argc, argv)
          # A forwarding call set the word itself (`forward_call`).
          return argc if @forwarding
          kwargs = node.kwargs
          if kwargs && Scope.literal_keywords?(kwargs)
            # `literal_keywords?` found a Symbol literal in each key.
            keys = kwargs.pairs.each_slice(2).map do |key, _|
              literal = key #: Hir::Literal
              literal.value #: Symbol
            end
            @f.store(@f.symbol_value(@f.symbol(@l.keyword_table([keys.size, *keys]))), @task_addr, off(@task, "kw"), region: :task)
            return argc
          end
          # Proc#call and Proc#yield pass a `**h` on to the block as a yield
          # does, also an empty one (vm_call_opt_call).
          # Proc#call and Proc#yield pass even an empty `**h` on to the block
          # as a yield does (vm_call_opt_call).
          if lent_keywords?(node)
            return kernel(node.is_a?(Hir::Send) && %i[call yield].include?(node.name) ? "zr_kw_argc_lent_yield" : "zr_kw_argc_lent", argc, argv)
          end
          return kernel(node.is_a?(Hir::Send) && %i[call yield].include?(node.name) ? "zr_kw_argc_yield" : "zr_kw_argc", argc, argv) if node.kwargs
          if node.args.any?(Hir::Splat)
            return kernel(node.is_a?(Hir::Send) && %i[call yield].include?(node.name) ? "zr_kw_ruby2_out_yield" : "zr_kw_ruby2_out", argc, argv)
          end

          argc
        end

        # The mode for `zr_dispatch`: 0 for an implicit or `self` receiver,
        # 1 for a bare identifier, 2 for an explicit receiver (visibility
        # applies).
        #: (Hir::Send node) -> Integer
        def send_mode(node)
          return SEND_CORE | SEND_INTERNAL if built_send?(node)

          private_too = @funcalls&.[](node)
          mode = if node.vcall then 1
                 elsif private_too.nil? ? explicit?(node) : !private_too then 2
                 else 0
                 end
          # A literal `send` in the core is rb_funcall: the program's own
          # method answers it, as any send from CRuby's C does.
          mode |= SEND_CORE if (core_send?(node.name) || type_test?(node)) && private_too.nil?
          mode |= SEND_INTERNAL if c_stand_in?
          mode |= SEND_REOPENED if @l.support?
          node.using ? mode | SEND_USING : mode
        end

        # Whether the build made the send, for what ruby's compiler does with
        # no send or with one of its own (`$@`, `END { }`, `3r`, the raise of
        # a `case/in`). So the core's own method answers it, a private one
        # too, whatever the program defined. The `new` of
        # NoMatchingPatternKeyError is a send in ruby too.
        #: (Hir::Send node) -> bool
        def built_send?(node) = node.recv.is_a?(Hir::Core) && node.name != :new

        # Whether a send of `name` finds the core's own method: in eval's
        # compiler for every name, as ruby's compiler is C that sends
        # nothing by name; in the core library for any name but PROTOCOL,
        # for `each` as CRuby's C sends it (`native_each?`), and for an
        # operator as CRuby's C sends it (`native_operators?`); never in a
        # def that CRuby writes in Ruby alone (`sends_all?`).
        #: (Symbol name) -> bool
        def core_send?(name)
          return true if @l.support?
          return false unless @l.internal?
          return false if sends_all?
          return native_operators? if Hir::CoreDef::SENT_OPS.include?(name)

          name == :each ? native_each? : !PROTOCOL.include?(name)
        end

        # Whether `node` is the core's own `Const === x`, which reads any
        # object: a type test in ruby's C, as its `when Const` is (`eqq_mode`).
        #: (Hir::Send node) -> bool
        def type_test?(node) = node.name == :=== && !node.recv.nil? && eqq_mode(node.recv) != 0

        #: (Hir::Send node, String recv, String argv, String argc) -> String
        def dispatch(node, recv, argv, argc)
          at_node(node)
          argc = keyword_argc(node, argc, argv)
          activate(node)
          if node.opt && !owner_using?(node) && !traced?
            opt_send(node, recv, argc, argv)
          elsif Hir::Escape::BLOCK_CALLS.include?(node.name) && node.block.nil? && !owner_using?(node) && raw_block_recv?(node.recv)
            checked(kernel("zr_opt_block_call", recv, sym_word(node.name), argc, argv, imm(send_mode(node))))
          elsif math_call?(node)
            math_send(node, recv, argc, argv)
          elsif node.name == :new && !@l.plain_new?
            checked(new_send(node, recv, argc, argv, @qnil))
          else
            cached_send(node, recv, argc, argv, @qnil)
          end
        end

        # Whether the code here runs one time: the top level of a program, a
        # class body or an eval's string, outside of loops. A site there
        # finds its cell empty, so all that it does itself would be code
        # that no run needs. It only calls the kernel.
        #: () -> bool
        def one_time? = @f.once && @loops.empty?

        # Whether `node` calls the method that this def makes, on self or on
        # any other object, as the methods of a tree do.
        #: (Hir::Send node) -> bool
        def calls_itself?(node)
          d = @def
          @kind == :def && d.is_a?(Hir::Def) && node.name == d.name
        end

        # Whether `node` is `Math.f(x)` (MATH_CALLS) with one plain argument.
        #: (Hir::Send node) -> bool
        def math_call?(node)
          return false if one_time?

          recv = node.recv
          MATH_CALLS.key?(node.name) && recv.is_a?(Hir::ConstRead) && recv.name == :Math && [nil, :top].include?(recv.scope) &&
            node.args.size == 1 && !Scope.spread?(node.args) && node.block.nil? && node.kwargs.nil? && !owner_using?(node) && !traced?
        end

        # `Math.f(x)`: when the constant is Math (its class is Math's
        # singleton class) and its functions are the core's, the kernel's
        # fast path for a Float or an Integer, which Math's own method calls
        # first. Any other value, a value out of the domain, and any other
        # receiver make the send, which converts or raises.
        #: (Hir::Send node, String recv, String argc, String argv) -> String
        def math_send(node, recv, argc, argv)
          fast = @f.label
          heap = @f.label
          slow = @f.cold(@f.label)
          done, (result,) = @f.block(["i64"]) #: [String, [String]]
          @f.brif(cellp(recv), heap, slow)
          switch(heap)
          klass = class_word(recv)
          @f.brif(@f.band(@f.icmp("eq", klass, global("G_MATH_META")), gates_clear("GATE_MATH")), fast, slow)
          switch(fast)
          x = @f.fetch("i64", argv)
          which = MATH_CALLS.fetch(node.name)
          r = which.zero? ? kernel("zr_math_sqrt_fast", x) : kernel("zr_math_call_fast", imm((which * 2) + 1), x)
          answered(r, done, slow)
          switch(slow)
          @f.jump(done, [cached_send(node, recv, argc, argv, @qnil)])
          switch(done)
          result
        end

        # Whether `recv` reads a `&b` parameter bound to the block as given
        # (`Params#raw_block?`), in this scope or an enclosing scope.
        #: (Hir::node? recv) -> bool
        def raw_block_recv?(recv)
          recv.is_a?(Hir::Local) && scope_at(recv.depth).raw_block == recv.name
        end

        # The calls of OPT_ENTRIES, such as `recv[i]` and `recv << v`. The
        # site does most of them itself for one core class (`element`). A
        # receiver of a core class with a fast path goes to the kernel's
        # entry, which tests the method's gate and calls it. All other
        # receivers use the site's cell.
        #: (Hir::Send node, String recv, String argc, String argv) -> String
        def opt_send(node, recv, argc, argv)
          entry, classes = OPT_ENTRIES.fetch(node.name)
          core_way = -> { checked(kernel(entry, recv, sym_word(node.name), argc, argv, imm(send_mode(node)))) }
          return core_way.call if one_time?

          owner = in_place_class(node)
          heap = @f.label
          core = @f.label
          other = @f.aside(@f.label)
          done, (result,) = @f.block(["i64"]) #: [String, [String]]
          pointer = @f.band(@f.icmp("eq", @f.band(recv, imm(7)), imm(0)), @f.icmp("ugt", recv, @qnil))
          @f.brif(pointer, heap, other)
          switch(heap)
          klass = class_word(recv)
          if owner
            here = @f.label
            rest = @f.label
            # A `<<` is for a String as often as for an Array.
            [rest, core].each { |way| @f.aside(way) } unless node.name == :<<
            @f.brif(@f.icmp("eq", klass, global(owner)), here, rest)
            switch(here)
            element(CallSite.new(node: node, recv: recv, argv: argv, done: done), core)
            switch(rest)
            classes -= [owner]
          end
          if classes.empty?
            @f.jump(other)
          else
            hash = @f.label if owner && classes == ["G_HASH"]
            @f.brif(classes.map { |g| @f.icmp("eq", klass, global(g)) }.reduce { |a, b| @f.bor(a, b) }, hash || core, other)
            if hash
              switch(hash)
              hash_element(CallSite.new(node: node, recv: recv, argv: argv, done: done), other)
            end
          end
          switch(core)
          @f.jump(done, [core_way.call])
          switch(other)
          @f.jump(done, [cached_send(node, recv, argc, argv, @qnil)])
          switch(done)
          result
        end

        # A send through the site's own cell (lib/zr/runtime/kernel/cache.rb). The
        # cell keeps the method of the first receiver class at this site.
        # The site tests the cell inline: a fixnum's class is Integer, a
        # flonum's is Float, and a heap object's class is in its header.
        # If that class is the cell's, the site runs the form that the cell
        # has (`cell_ways`) or calls its function (`call_entry`). All other
        # cases (a different special constant, an empty cell) go to the
        # kernel's send, which tests the site's other cells and fills one.
        # A site under `using` tests its cell in the same way (the cell has
        # the result of the lookup with its refinements, and the task has
        # the refinements for the callee). A site in a `refine` block always
        # calls the kernel.
        #
        # The result is checked: an unwind goes to the landing block, and
        # only the calls have a test for it. With `raw`, the caller does
        # that, and gets the result as the call gave it.
        # @rbs node: Hir::Send
        # @rbs recv: String
        # @rbs argc: String
        # @rbs argv: String
        # @rbs blk: String
        # @rbs mode: Integer
        # @rbs cc: String?
        # @rbs raw: bool
        # @rbs return: String
        def cached_send(node, recv, argc, argv, blk, mode: send_mode(node), cc: nil, raw: false)
          if one_time?
            result = kernel("zr_dispatch", imm(0), recv, sym_word(node.name), argc, argv, imm(mode), blk)
            return raw ? result : checked(result)
          end

          cc ||= site_cache(node, "ic", "CallCache")
          forms = site_forms(node)
          first = first_form(node, forms)
          slow = -> { kernel("zr_send_cached", cc, recv, sym_word(node.name), argc, argv, blk, imm(mode | site_mode(node, forms, first))) }
          return raw ? slow.call : checked(slow.call) if owner_using?(node)

          hit = @f.label
          miss = @f.cold(@f.label)
          merge, (result,) = @f.block(["i64"]) #: [String, [String]]
          done, (value,) = raw ? [merge, [result]] : @f.block(["i64"]) #: [String, [String]]
          nil_p = node.name == :nil? && node.args.empty? && node.block.nil? && node.kwargs.nil? && !traced?
          nil_before_class(recv, done) if nil_p
          klass = receiver_class(node, recv)
          nil_after_class(klass, done) if nil_p
          question_gate(node, klass, argv, done)
          site = CallSite.new(node: node, cc: cc, recv: recv, argv: argv, merge: merge, done: done)
          cell_ways(site, klass, forms, first, hit, miss)
          switch(hit)
          @f.jump(merge, [call_entry(site, argc, blk)])
          switch(miss)
          @f.jump(merge, [slow.call])
          switch(merge)
          return result if raw

          @f.jump(done, [checked(result)])
          switch(done)
          value
        end

        # The bits of the mode that tell the kernel what the site does
        # itself, so that it fills the site's cells for that.
        #: (Hir::Send node, Array[Symbol] forms, Symbol? first) -> Integer
        def site_mode(node, forms, first)
          mode = 0
          mode |= SEND_COUNTED if direct_site?(node)
          mode |= SEND_PLACE if forms.intersect?(ACCESSOR_FORMS)
          mode |= @l.const(FORMS.fetch(first)) << SEND_FIRST if first
          mode
        end

        # The way from the receiver's class `klass` to what the site's cell
        # has for it: one of the site's forms, which runs in place, or the
        # call, at `hit`. A class that the cell does not have goes to `miss`.
        #
        # A site with forms tests the common one first (`first_form`, or
        # else the call). A cell with that form has the class in place of the
        # form's number, so the one compare is also the test of the class.
        #: (CallSite site, String klass, Array[Symbol] forms, Symbol? first, String hit, String miss) -> void
        def cell_ways(site, klass, forms, first, hit, miss)
          return @f.brif(cell_hit(site.cc, klass), hit, miss) if forms.empty?

          here = first ? @f.label : hit
          rest = first ? @f.aside(@f.label) : @f.label
          other = @f.label
          form = cell_word(site.cc, "form")
          @f.brif(@f.icmp("eq", klass, form), here, rest)
          switch(rest)
          @f.brif(cell_hit(site.cc, klass), other, miss)
          switch(other)
          (forms - [first]).each do |name|
            inside = @f.label
            onward = @f.label
            @f.brif(@f.icmp("eq", form, imm(@l.const(FORMS.fetch(name)))), inside, onward)
            switch(inside)
            in_place(name, site, klass, hit)
            switch(onward)
          end
          @f.jump(hit)
          return unless first

          switch(here)
          in_place(first, site, klass, hit)
        end

        # A word of the call cell `cc`.
        #: (String cc, String field) -> String
        def cell_word(cc, field) = @f.fetch("i64", cc, off(@l.layout("CallCache"), field), region: :sites)

        # The call of the method that the site's cell has. A site with a
        # fixed number of arguments, four at most, gives them in registers
        # to the function that the cell has for that number (`place`,
        # `zr_entry_call`): there is no count and no keyword word for the
        # callee to check, and it finds the entry and the node in the cell.
        # Any other site gives an address and a count to the method's
        # generic function.
        #: (CallSite site, String argc, String blk) -> String
        def call_entry(site, argc, blk)
          unless direct_site?(site.node)
            args = [site.recv, argc, site.argv, cell_word(site.cc, "entry"), blk, cell_word(site.cc, "found")]
            return @f.call_indirect_val(@f.sig(ABI.fetch(:def), "i64"), cell_word(site.cc, "fn"), args)
          end

          fn = cell_word(site.cc, "place")
          given = site.node.args.each_index.map { |i| @f.fetch("i64", site.argv, 8 * i) }
          run_copy(site, fn, given)
          free_staged(site)
          @f.call_indirect_val(@f.sig(ABI.fetch(Function.direct_abi(given.size)), "i64"), fn, [site.recv, site.cc, blk, *given])
        end

        # An inline copy of the unit's def with the site's name (`Inline`),
        # if the cell's function `fn` is that def. The copy leaves an
        # uncommon value to the call, which comes next.
        #: (CallSite site, String fn, Array[String] given) -> void
        def run_copy(site, fn, given)
          d = inline_candidate(site.node)
          return unless d

          copy = @f.label
          plain = @f.label
          # A whole body needs the call for uncommon values only. A copy
          # that only starts the body leaves the rest to the call.
          @f.aside(plain) if Inline.pure?(d.body, [given.size + 1])
          @f.brif(@f.icmp("eq", fn, @f.func_addr(@f.callee(@l.def_name(d), ABI.fetch(Function.direct_abi(given.size)), "i64"))), copy, plain)
          switch(copy)
          @f.jump(site.done, [inline_body(d, site.recv, given, plain)])
          switch(plain)
        end

        # The slots of the site's receiver and arguments are free before a
        # call that gives them in registers: the callee keeps them alive. A
        # write keeps its value, which is the value of the site too.
        #: (CallSite site) -> void
        def free_staged(site)
          kept = site.node.write ? 1 : 0
          slots = @f.iadd(site.argv, imm(-8))
          (0..(site.node.args.size - kept)).each { |i| @f.store(@qnil, slots, 8 * i, mark: IR::Inst::CLEAR) }
        end

        # `x.nil?` while no class has defined the name (GATE_NIL_P): true
        # for nil here, before any class is read. False at `have` for a
        # receiver whose class is ranked (under Object, where Kernel's
        # `nil?` applies; `nil_after_class`). The cell for all others.
        #: (String recv, String merge) -> void
        def nil_before_class(recv, merge)
          is_nil = @f.label
          not_nil = @f.label
          @f.brif(@f.band(gate_clear("GATE_NIL_P"), @f.icmp("eq", recv, @qnil)), is_nil, not_nil)
          switch(is_nil)
          @f.jump(merge, [imm(@l.const("QTRUE"))])
          switch(not_nil)
        end

        #: (String klass, String merge) -> void
        def nil_after_class(klass, merge)
          not_nil = @f.label
          cell_path = @f.aside(@f.label)
          @f.brif(@f.band(gate_clear("GATE_NIL_P"), ranked?(klass)), not_nil, cell_path)
          switch(not_nil)
          @f.jump(merge, [imm(@l.const("QFALSE"))])
          switch(cell_path)
        end

        # The receiver's class. The compiler knows the class of a literal
        # symbol, nil, true or false receiver. For example, a `case` branch
        # on a symbol sends `:sym === x` to the literal.
        #: (Hir::Send node, String recv) -> String
        def receiver_class(node, recv)
          known = literal_class(node.recv)
          return global(known) if known

          have, (klass,) = @f.block(["i64"]) #: [String, [String]]
          if INTEGER_NAMES.include?(node.name) || @l.hints.numeric?(node.name)
            fixnum = @f.label
            other = @f.label
            @f.brif(@f.icmp("ne", @f.band(recv, imm(1)), imm(0)), fixnum, other)
            switch(fixnum)
            @f.jump(have, [global("G_INTEGER")])
            switch(other)
          end
          if FLONUM_NAMES.include?(node.name)
            flonum = @f.aside(@f.label)
            rest = @f.label
            @f.brif(@f.icmp("eq", @f.band(recv, imm(3)), imm(2)), flonum, rest)
            switch(flonum)
            @f.jump(have, [global("G_FLOAT")])
            switch(rest)
          end
          heap = @f.label
          special = @f.cold(@f.label)
          @f.brif(cellp(recv), heap, special)
          switch(heap)
          @f.jump(have, [class_word(recv)])
          # nil, true, false, a symbol and a flonum each have a class, as a
          # fixnum does. A site that sends to one (`x.nil?` on nil, a
          # symbol's `to_proc`, `respond_to?` on a flag) hits its cell as
          # for a fixnum. The kernel reads the class with one call on this
          # slow path. Inline tests at every site would add a tenth to the
          # runtime's code.
          switch(special)
          @f.jump(have, [kernel("zr_class_of", recv)])
          switch(have)
          klass
        end

        # `recv.is_a?(K)` uses only the receiver's class while no class
        # has defined the name (GATE_IS_A). It uses no cell, because a
        # site with receivers of many classes would thrash the cells.
        #: (Hir::Send node, String klass, String argv, String merge) -> void
        def question_gate(node, klass, argv, merge)
          gate = QUESTION_GATES[node.name]
          return unless gate && node.args.size == 1 && node.block.nil? && node.kwargs.nil? && !node.args[0].is_a?(Hir::Splat) && !traced?

          gated = @f.label
          cell_path = @f.aside(@f.label)
          @f.brif(gate_clear(gate), gated, cell_path)
          switch(gated)
          if node.name == :instance_of?
            answered(kernel("zr_instance_of_fast", klass, @f.fetch("i64", argv, 0)), merge, cell_path)
          else
            is_a_in_place(klass, @f.fetch("i64", argv, 0), merge, cell_path)
          end
          switch(cell_path)
        end

        # The Proc of a `&value`. A `&:name` in the code of the core or of
        # eval support is its own `x.name`, which finds the core's method.
        #: (Hir::BlockPass node, String value) -> String
        def passed_block(node, value)
          literal = node.value
          name = literal.value if literal.is_a?(Hir::Literal)
          return checked(kernel("zr_block_pass", value)) unless name.is_a?(Symbol) && core_send?(name)

          mode = 2 | SEND_CORE
          mode |= SEND_INTERNAL if c_stand_in?
          mode |= SEND_REOPENED if @l.support?
          checked(kernel("zr_core_sym_to_proc", value, imm(mode)))
        end

        # The send with a block: a descriptor for a block literal (the
        # site catches its own `break` on return), or the `&value`.
        #: (Hir::Send node, String recv, String argv, String argc) -> String
        def call_with_block(node, recv, argv, argc)
          given = node.block
          if given.is_a?(Hir::BlockPass)
            # The site's refinements are active when `&value` becomes a
            # Proc, so `&:name` and a refined `to_proc` use them.
            value = expr(given.value)
            at_node(node)
            activate(node)
            proc = passed_block(given, value)
            # A `to_proc` that ran took what the task held for the next
            # call, so the keywords and the refinements of this one go there
            # after it.
            argc = keyword_argc(node, argc, argv)
            activate(node)
            # A program's `new(&blk)` is a send of Class#new with a frame,
            # also for `&nil`, as ruby compiles any block argument. The
            # core's `new` has no frame, as in C.
            return checked(new_send(node, recv, argc, argv, proc)) if node.name == :new && @l.internal?

            return cached_send(node, recv, argc, argv, proc)
          end

          # Not a `&value`, so a block literal.
          literal = node.block #: Hir::Block
          site, block = make_block(literal, method: node.name == :define_method)
          at_node(node)
          argc = keyword_argc(node, argc, argv)
          activate(node)
          # ruby's opt_new takes no block: a traced program sends `new` with
          # one, so a :c_call sees Class#new.
          inline_new = node.name == :new && !traced? && !@l.plain_new?
          catching_break(site) { inline_new ? new_send(node, recv, argc, argv, block) : cached_send(node, recv, argc, argv, block, raw: true) }
        end

        # `recv.new(...)`, with its block if it has one: the kernel's
        # opt_new, with a cell for `new` and one for `initialize`.
        #
        # A program's `Klass.new(...)` with no block does opt_new's work
        # inline while the cell has Class#new (FORM_NEW). It gets the
        # object from the class's allocator, then sends `initialize` as a
        # normal call, through the site's own cell. So a def's direct entry
        # gets the arguments in place. Class#new has no frame on this path,
        # as in the kernel. When `initialize` is the core's, the cell has the
        # function that makes the whole object (FORM_MADE). Any other
        # receiver or `new`, or a stale cell, uses the kernel's path, which
        # fills the cell.
        #: (Hir::Send node, String recv, String argc, String argv, String blk) -> String
        def new_send(node, recv, argc, argv, blk)
          cc = one_time? ? imm(0) : cache("ic", "CallCache", 2)
          slow = -> { kernel("zr_new_cached", cc, recv, argc, argv, blk, imm(send_mode(node))) }
          return slow.call unless new_in_place?(node)

          heap = @f.label
          same = @f.label
          hit = @f.label
          other = @f.label
          whole = @f.label
          kept = @f.label
          miss = @f.cold(@f.label)
          merge, (result,) = @f.block(["i64"]) #: [String, [String]]
          @f.brif(cellp(recv), heap, miss)
          switch(heap)
          @f.brif(cell_hit(cc, class_word(recv)), same, miss)
          switch(same)
          form = cell_word(cc, "form")
          @f.brif(@f.icmp("eq", form, imm(@l.const("FORM_NEW"))), hit, other)
          switch(hit)
          made = staged([checked(kernel("zr_class_new_object", recv))], evaluate: ->(value) { value }) do |slot|
            cached_send(initializer(node), @f.fetch("i64", slot), argc, argv, @qnil, cc: site_cache(node, "init", "CallCache"))
            @f.fetch("i64", slot)
          end
          @f.jump(merge, [made])
          switch(other)
          @f.brif(@f.icmp("eq", form, imm(@l.const("FORM_MADE"))), whole, miss)
          switch(whole)
          maker = cell_word(cc, "place")
          # A maker raises nothing. False means that it left the call to
          # Class#new.
          v = @f.call_indirect_val(@f.sig(%w[i64 i64 i64], "i64"), maker, [recv, argc, argv])
          @f.brif(@f.icmp("eq", v, imm(@l.const("QFALSE"))), miss, kept)
          switch(kept)
          @f.jump(merge, [v])
          switch(miss)
          @f.jump(merge, [slow.call])
          switch(merge)
          result
        end

        # Whether a `new` site uses the inline path: in a program (not the
        # core), with an explicit receiver (so the cell has only a public
        # `new`), with no block (a `new` with a block calls Class#new with
        # a frame), not traced, and not in a `refine` block.
        #: (Hir::Send node) -> bool
        def new_in_place?(node)
          explicit?(node) && node.block.nil? && !@l.internal? && !traced? && !owner_using?(node) && !one_time?
        end

        # The `initialize` that a `new` site sends to its object: an
        # implicit call, private permitted, with the site's arguments.
        #: (Hir::Send node) -> Hir::Send
        def initializer(node)
          node.dup.tap do |n|
            n.recv = nil
            n.name = :initialize
            n.opt = false
          end
        end

        # The block literal's descriptor and its site number. The
        # descriptor is a Proc image in a slot of this record, written
        # only by stores. It is not a cell unless a kernel def keeps the
        # block (`zr_block_proc`, lib/zr/runtime/kernel/proc.rb). Its flags mark
        # it as on the stack and already marked, so the collector reads
        # nothing through it. This frame roots all that it refers to.
        #: (Hir::Block block, ?method: bool) -> [Integer, String]
        def make_block(block, method: false)
          fn = @l.block(block, self, method: method)
          site = (@sites += 1)
          # The target of a `return` in the block. A block in a method
          # refers to that method's frame. A block in another block refers
          # to the outer block's target, unless the outer block is a lambda.
          # A lambda is the innermost frame that a return can leave, so the
          # target is known only when the proc is called.
          serial = frame_serial
          ret_home, ret_serial = if @kind == :block
                                   [@f.csel(lambda?, @rec, proc_field("ret_home")), @f.csel(lambda?, serial, proc_field("ret_serial"))]
                                 else
                                   [@rec, serial]
                                 end
          fields = {
            "fn" => @f.func_addr(@f.callee(fn, ABI.fetch(:block), "i64")),
            "meta" => @f.symbol_value(@f.symbol("zr_meta_#{fn}")),
            "env" => @env, "self" => @self, "cref" => @cref, "blk" => @blk,
            "home" => @rec, "serial" => serial, "site" => imm(site),
            "ret_home" => ret_home, "ret_serial" => ret_serial,
            "spread" => imm(block.params.spread? ? 1 : 0), "lambda" => imm(0), "passed" => imm(0)
          }
          desc = @f.stack_addr(@f.slot(@proc_layout.size))
          basic = @l.layout("RBasic")
          @f.store(imm(%w[T_PROC FL_ALLOCATED FL_STACK].sum { |c| @l.const(c) }), desc, off(basic, "flags"))
          @f.store(global("G_PROC"), desc, off(basic, "klass"))
          fields.each { |name, v| @f.store(v, desc, off(@proc_layout, name)) }
          [site, desc]
        end

        # The result of the block's call. A `break` from the block literal
        # at `site` gives the result. Any other unwind goes to the landing
        # block.
        #: (Integer site) { () -> String } -> String
        def catching_break(site)
          r = yield
          fine = @f.label
          signal = @f.label
          merge, (result,) = @f.block(["i64"]) #: [String, [String]]
          @f.brif(@f.icmp("eq", r, qundef), signal, fine)
          switch(fine)
          @f.jump(merge, [r])
          switch(signal)
          caught = kernel("zr_catch_break", @rec, imm(site))
          ours = @f.label
          @f.brif(@f.icmp("eq", caught, qundef), landing, ours)
          switch(ours)
          @f.jump(merge, [caught])
          switch(merge)
          result
        end

        # `super(args)`: the arguments are staged as for a send, then the
        # runtime finds the next method after this frame's owner. A bare
        # `super` in a block first checks whether `define_method` made the
        # block a method, because CRuby raises for that case.
        #: (Hir::Super node) -> String
        def super_call(node)
          if node.in_block
            at_node(node)
            checked(kernel("zr_zsuper_in_block", @rec))
          end
          args = node.args + keyword_args(node)
          if args.any?(Hir::Splat)
            staged([], 1) do |_, base|
              ary = gather(args, base, node)
              super_staged(node, array_ptr(ary), array_len(ary))
            end
          else
            staged(args) { |slots| super_staged(node, slots, imm(args.size)) }
          end
        end

        #: (Hir::Super node, String argv, String argc) -> String
        def super_staged(node, argv, argc)
          site = nil #: Integer?
          given = node.block
          blk = case given
                when nil then @blk
                when Hir::BlockPass
                  value = expr(given.value)
                  at_node(node)
                  passed_block(given, value)
                else
                  site, block = make_block(given)
                  block
                end
          at_node(node)
          argc = keyword_argc(node, argc, argv)
          activate(node)
          call = -> { kernel("zr_super", cache("sc", "SuperCache"), @rec, argc, argv, blk) }
          (site ? catching_break(site, &call) : checked(call.call)).tap { deactivate(node) }
        end

        # A bare `super` that the builder could not expand (no enclosing
        # def). The runtime raises for it.
        #: (Hir::ZSuper node) -> String
        def zsuper(node)
          at_node(node)
          checked(kernel("zr_zsuper_outside", @rec))
        end
      end
    end
  end
end
