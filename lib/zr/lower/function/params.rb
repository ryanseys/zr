# frozen_string_literal: true

module Zr
  class Lower
    class Function
      # Binds the arguments to the parameters. A method binds from `argc`
      # and `argv` with CRuby's arity errors. A block binds leniently with
      # the block-argument rules. The task's keyword word tells how the
      # keywords arrive (lib/zr/runtime/kernel/send.rb, `zr_kw_pass`): a flagged
      # trailing Hash, or trailing values with a table of their keys. The
      # word is read and cleared here.
      # @rbs module-self: Function
      module Params
        # @rbs @blk: String
        # @rbs @body: Hir::node?
        # @rbs @bound: Array[Symbol]?
        # @rbs @def: Hir::owner?
        # @rbs @direct: bool
        # @rbs @f: IR::Function
        # @rbs @has_env: bool
        # @rbs @kind: Function::kind
        # @rbs @l: Lower
        # @rbs @name: String
        # @rbs @qnil: String
        # @rbs @raw_block: Symbol?
        # @rbs @rec: String
        # @rbs @self: String
        # @rbs @slot_of: Hash[Symbol, Integer]
        # @rbs @kw_mut: String?
        # @rbs @forwards: bool?
        # @rbs @forward_at: Integer?
        # @rbs @forwarding: bool?
        # @rbs @task: Machine::Layout
        # @rbs @task_addr: String
        # @rbs @twin_of: String?

        private

        #: () -> void
        def bind_params
          case @kind
          when :def then @direct ? bind_direct(own_params) : bind_method(own_params, @f.args[1], @f.args[2])
          when :block then bind_block(own_params)
          end
        end

        # The direct ABI: the arguments are in registers, as many as the
        # def declares, with undef for each optional one that the call does
        # not give. The site or zr_direct_fn has proved the count.
        #: (Hir::Params p) -> void
        def bind_direct(p)
          check_block(p, @blk)
          given = @f.args.drop(3)
          p.required.each { |name| bind(name, given.shift) }
          bind_block_param(p, @blk)
          p.optional.each do |name, default|
            v = given.shift #: String
            bind(name, value_or(@f.icmp("ne", v, qundef), v) { expr(default) })
          end
        end

        #: (Hir::Params p, String argc, String argv) -> void
        def bind_method(p, argc, argv)
          return bind_forwarding(p, argc, argv) if forwards?(p)

          if keywords?(p)
            kw = take_keywords(p, argc, argv)
            argc = kw.count
          else
            argc = drop_keywords(argc, argv, p.rest? ? :def : nil)
          end
          # `**nil` refuses keywords before the count is checked, as
          # CRuby's setup_parameters_complex does.
          check_keywords(p, kw) if kw && p.kwrest == :nokey
          more_args(p, argc, argv) if attributes.include?(:more_args)
          check_arity(p, argc)
          bind_given(p, argc, argv, kw, @blk, strict: true)
        end

        # Whether the def's `...` (or its anonymous `*`, `**` and `&`) only
        # forwards (`Hir::Escape.forward_only?`): then the arguments stay
        # where the caller put them, and each forwarding call passes them
        # on from there (`Sends#forward_call`), with no Array or Hash, as
        # CRuby's VM forwards them. Nothing can read the locals otherwise:
        # no Env, Binding, eval or hook.
        #: (Hir::Params p) -> bool
        def forwards?(p)
          known = @forwards
          return known unless known.nil?

          @forwards = @kind == :def && p.rest == :* && p.kwrest == :** && p.block == :& && p.optional.empty? && p.post.empty? &&
                      p.keywords.empty? && p.required.all?(Symbol) && !@has_env && !@l.traced? &&
                      !Hir::Locals.opens_locals?(@body, computed: !@l.internal?) && Hir::Escape.forward_only?([@body, *default_expressions])
        end

        # The prologue of a forwarding def: it keeps its argument count,
        # its argument vector and its keyword word in record slots, as
        # Fixnums, and binds only its leading parameters and its block.
        #: (Hir::Params p, String argc, String argv) -> void
        def bind_forwarding(p, argc, argv)
          at = @forward_at = reserve(3)
          kw = take_keyword_word
          [argc, argv, kw].each_with_index do |v, i|
            @f.store(@f.bor(@f.ishl(v, imm(1)), imm(1)), @rec, value_offset(at + i), mark: IR::Inst::PLAIN)
          end
          check_arity(p, kernel("zr_kw_positional", kw, argc))
          p.required.each_with_index { |name, i| bind(name, arg_at(argv, imm(i))) }
          %i[* **].each { |name| bind(name, @qnil) }
          bind_block_param(p, @blk)
        end

        # The forwarding def's count, vector and keyword word (`bind_forwarding`).
        #: () -> [String, String, String]
        def forwarded
          at = @forward_at #: Integer
          Array.new(3) { |i| @f.sshr(@f.fetch("i64", @rec, value_offset(at + i)), imm(1)) } #: [String, String, String]
        end

        # A lambda checks its arity and never spreads. One function serves
        # both cases, so the Proc's flag decides at run time.
        #: (Hir::Params p) -> void
        def bind_block(p)
          return strict_empty(p) if p.names.empty? && p.plain? && !p.no_block?

          argc = @f.args[1]
          argv = @f.args[2]
          keyworded = nil
          if keywords?(p)
            kw = take_keywords(p, argc, argv)
            argc = kw.count
            # Keywords given to a block that takes them stop a lone Array
            # from spreading, as setup_parameters_complex allows no
            # autosplat with keywords.
            keyworded = @f.bor(@f.icmp("ne", kw.table, imm(0)), @f.icmp("ne", keyword_hash(kw), @qnil))
          else
            # So do keywords given to any block but a simple one (only
            # leading required parameters), also an empty `**h`.
            unless p.simple? || !p.spread?
              keyworded = @f.icmp("ne", @f.fetch("i64", @task_addr, off(@task, "kw")), imm(0))
            end
            argc = drop_keywords(argc, argv, p.rest? ? :block : nil)
          end
          check_keywords(p, kw) if kw && p.kwrest == :nokey
          go = @f.label
          strict = @f.label
          @f.brif(lambda?, strict, go)
          switch(strict)
          check_arity(p, argc)
          @f.jump(go)
          switch(go)
          # A block that spreads (`|a, b|`) calls the kernel to spread one
          # Array argument. A block that does not (`|x|`) takes the
          # arguments as given, with no call.
          keep = p.spread? ? value_offset(reserve(1)) : nil
          if keep
            out = @f.stack_addr(@f.slot(8))
            spread = @f.csel(lambda?, imm(0), imm(1))
            spread = @f.csel(keyworded, imm(0), spread) if keyworded
            # The kernel puts the spread Array there, so the slot is in use.
            @f.store(@qnil, @rec, keep)
            argc = @f.sshr(checked(kernel("zr_block_args", argc, argv, spread, out, @f.iadd(@rec, imm(keep)))), imm(1))
            argv = @f.fetch("i64", out)
          end
          bind_given(p, argc, argv, kw, call_block, strict: false)
        end

        # Checks the keywords and the block, then binds the parameters in
        # CRuby's order. What the call gave goes to its locals first, which
        # runs no Ruby code. Then the defaults run in order, and at last each
        # pattern (`(a, b)`) takes its argument apart. So neither a default
        # nor a `to_ary` can change what the call gave: not the Array that a
        # block spreads over its parameters, nor the shape of the keywords.
        # A default runs only if no optional argument after it was given, so
        # those need no place of their own before it.
        #: (Hir::Params p, String argc, String argv, KeywordArgs? kw, String blk, strict: bool) -> void
        def bind_given(p, argc, argv, kw, blk, strict:)
          check_keywords(p, kw) if kw && p.kwrest != :nokey
          check_block(p, blk)
          avail = bind_positional(p, argc, argv, strict: strict)
          # Only `_` and names like `_x` can repeat. The first one is the
          # local, and the optional ones stand before those that follow.
          bound_names.concat(p.optional.map(&:first))
          late = bind_keywords(p, kw)
          bind_block_param(p, blk)
          p.optional.each_with_index do |(name, default), i|
            present = @f.icmp("slt", imm(i), avail)
            write_local(slot_of(name), 0, arg_or_default(argv, imm(p.required.size + i), present) { expr(default) })
          end
          late.each { |name, present, default| default_only(present) { write_local(slot_of(name), 0, expr(default)) } }
          p.patterns.each do |pattern|
            whole = Hir::Params.local(pattern)
            destructure(pattern, read_local(slot_of(whole), 0, whole), {})
          end
        end

        # Raises if a block is given to a `&nil` parameter.
        #: (Hir::Params p, String blk) -> void
        def check_block(p, blk)
          checked(kernel("zr_no_block", blk)) if p.no_block?
        end

        # Binds a `&b` parameter to the block given.
        #: (Hir::Params p, String blk) -> void
        def bind_block_param(p, blk)
          name = p.block
          bind(name, block_param(blk)) if name && !p.no_block?
        end

        # The value of a `&b` parameter. If the scope only calls, passes
        # or tests it (`Hir::Escape`), it is the block as given (a Proc
        # that can still be on the caller's stack). Else it is a heap cell,
        # because the scope keeps it.
        #: (String blk) -> String
        def block_param(blk)
          @raw_block ? blk : kernel("zr_block_proc", blk)
        end

        # A `&b` parameter stays a stack block if every use in the body and
        # the parameter defaults permits it (`Hir::Escape`) and nothing in
        # the scope opens its locals (a Binding or an eval reads the Proc).
        # A hook's Binding of a traced frame escapes the frame's Env, which
        # makes the block a Proc then (zr_env_escape), so tracing changes
        # nothing that a program counts.
        #: (Hir::Params p) -> bool
        def raw_block?(p)
          name = p.block or return false
          return false if p.no_block?

          !Hir::Locals.opens_locals?(@body, computed: !@l.internal?) && Hir::Escape.raw_block?([@body, *default_expressions], name)
        end

        # A def's `*rest` or `**rest` that no argument fills can be the one
        # shared frozen Array or Hash (`zr_rest_of`, `zr_kw_rest_of`) if
        # the body only spreads it into a new one (`Hir::Escape`), and
        # nothing else can read it: no Env, no Binding or eval, and no
        # hook that gets a Binding of the frame.
        #: (Symbol name) -> bool
        def shared_rest?(name)
          @kind == :def && !@has_env && !@l.traced? && !Hir::Locals.opens_locals?(@body, computed: !@l.internal?) &&
            Hir::Escape.spread_only?([@body, *default_expressions], name)
        end

        # A block with no parameters accepts any arguments. A lambda
        # (including a `define_method` body) accepts none, and keywords
        # count as one Hash argument there. Either way the task's keyword
        # word is cleared, so that it cannot reach the body's first send.
        #: (Hir::Params p) -> void
        def strict_empty(p)
          argc = drop_keywords(@f.args[1], @f.args[2], nil)
          go = @f.label
          strict = @f.label
          @f.brif(lambda?, strict, go)
          switch(strict)
          check_arity(p, argc)
          @f.jump(go)
          switch(go)
        end

        #: (Hir::Params p) -> bool
        def keywords?(p)
          p.keywords.any? || !p.kwrest.nil?
        end

        #: (Symbol name) -> Integer
        def slot_of(name)
          @slot_of.fetch(name)
        end

        # Removes the call's keywords from the positional arguments. A
        # flagged Hash goes into a record slot (nil if none). A table's
        # values stay in place, where `bind_keywords` reads them by column.
        # The task's keyword word is cleared, so it cannot leak to a later
        # send.
        #: (Hir::Params p, String argc, String argv) -> KeywordArgs
        def take_keywords(p, argc, argv)
          at = value_offset(reserve(1))
          kw = take_keyword_word
          # A Hash that the call built for this call alone (KW_MUT, 2) can
          # be the def's kwrest (`bind_keywords`). The kernel takes the
          # flag as a word.
          @kw_mut = @f.uextend("i64", @f.icmp("eq", kw, imm(2)))
          table = @f.label
          hashed = @f.label
          have = @f.label
          none = @f.label
          merge, (count, hash, tab) = @f.block(%w[i64 i64 i64]) #: [String, [String, String, String]]
          # Above KW_LENT (3) the word is a table (kernel/send.rb).
          @f.brif(@f.icmp("ugt", kw, imm(3)), table, hashed)
          switch(table)
          @f.jump(merge, [@f.isub(argc, @f.fetch("i64", kw)), @qnil, kw])
          switch(hashed)
          @f.brif(@f.band(@f.icmp("ne", kw, imm(0)), @f.icmp("sgt", argc, imm(0))), have, none)
          switch(have)
          last = @f.isub(argc, imm(1))
          @f.jump(merge, [last, @f.fetch("i64", @f.iadd(argv, @f.ishl(last, imm(3)))), imm(0)])
          switch(none)
          @f.jump(merge, [argc, @qnil, imm(0)])
          switch(merge)
          @f.store(hash, @rec, at)
          KeywordArgs.new(hash_at: at, table: tab, count: count, argv: argv, shape: @l.cache_cell("kw", 8 * (1 + p.keywords.size)))
        end

        # The Hash of the keywords that a call gave, or nil.
        #: (KeywordArgs kw) -> String
        def keyword_hash(kw) = @f.fetch("i64", @rec, kw.hash_at)

        # A def or block that declares no keywords clears the task's word.
        # First, a table's values become one Hash argument, and a
        # ruby2_keywords rest (a def's or a block's function, `abi`) flags
        # that Hash. Returns the new argument count.
        #: (String argc, String argv, Symbol? abi) -> String
        def drop_keywords(argc, argv, abi)
          kw = @f.fetch("i64", @task_addr, off(@task, "kw"))
          fn = abi ? @f.func_addr(@f.callee(@twin_of || @name, ABI.fetch(abi), "i64")) : imm(0)
          quick = @f.label
          slow = @f.label
          merge, (count,) = @f.block(["i64"]) #: [String, [String]]
          @f.brif(@f.icmp("eq", kw, imm(0)), quick, slow)
          switch(quick)
          @f.jump(merge, [argc])
          switch(slow)
          # Clear the word here, not at entry. It is already zero at almost
          # every call, and a store of zero at entry costs every call.
          @f.store(imm(0), @task_addr, off(@task, "kw"), region: :task)
          @f.jump(merge, [kernel("zr_kw_undeclared", kw, argc, argv, fn)])
          switch(merge)
          count
        end

        #: () -> String
        def take_keyword_word
          kw = @f.fetch("i64", @task_addr, off(@task, "kw"))
          @f.store(imm(0), @task_addr, off(@task, "kw"), region: :task)
          kw
        end

        # A core def marked `Primitive.attr! :more_args` that gets more
        # arguments than it declares returns what its receiver's private
        # `more_args(name, *args)` gives, as a C method that takes any
        # count checks the count itself. The def needs no rest parameter,
        # so its common calls allocate no Array (`Hir::CoreDef.attributes`).
        #: (Hir::Params p, String argc, String argv) -> void
        def more_args(p, argc, argv)
          max = p.min_args + p.optional.size
          d = @def #: Hir::Def
          fail_unless(@f.icmp("sle", argc, imm(max))) { kernel("zr_more_args", @self, sym_value(d.name), argc, argv, @blk) }
        end

        # CRuby's messages: an exact count, `min+` with a rest, `min..max`
        # with optionals, then the names of missing required keywords.
        #: (Hir::Params p, String argc) -> void
        def check_arity(p, argc)
          req = p.min_args
          rest = p.rest?
          max = p.max_args || -1
          ok = if rest
                 @f.icmp("sge", argc, imm(req))
               elsif p.optional.empty?
                 @f.icmp("eq", argc, imm(req))
               else
                 @f.band(@f.icmp("sge", argc, imm(req)), @f.icmp("sle", argc, imm(max)))
               end
          required = p.required_keywords
          fail_unless(ok) do
            ids, n = required.empty? ? [imm(0), imm(0)] : keyword_ids(required)
            kernel("zr_wrong_arity_kw", argc, imm(req), imm(max), ids, n)
          end
        end

        # If `cond` is false, the block raises, and its return value leaves
        # the function.
        #: (String cond) { () -> String } -> void
        def fail_unless(cond)
          go = @f.label
          bad = @f.label
          @f.brif(cond, go, bad)
          switch(bad)
          leave(yield, opened: false)
          switch(go)
        end

        # The required, rest and post parameters. A block (`strict` false)
        # gets nil for missing arguments and discards extras. If there are
        # too few arguments, its post parameters get what remains after the
        # required ones. Returns how many arguments the optional parameters
        # get, or more.
        #: (Hir::Params p, String argc, String argv, strict: bool) -> String
        def bind_positional(p, argc, argv, strict:)
          req = p.min_args
          argc = @f.csel(@f.icmp("sgt", argc, imm(req + p.optional.size)), imm(req + p.optional.size), argc) if !strict && !p.rest
          p.required.each_with_index { |name, i| bind(name, strict ? arg_at(argv, imm(i)) : arg_or_nil(argc, argv, imm(i))) }
          avail = @f.isub(argc, imm(req))
          avail = @f.csel(@f.icmp("slt", avail, imm(0)), imm(0), avail) unless strict
          if p.rest?
            rest = p.rest #: Symbol
            given_opt = @f.csel(@f.icmp("slt", avail, imm(p.optional.size)), avail, imm(p.optional.size))
            start = @f.iadd(imm(p.required.size), given_opt)
            count = @f.isub(avail, given_opt)
            bind(rest, checked(kernel(shared_rest?(rest) ? "zr_rest_of" : "zr_ary_of", count, @f.iadd(argv, @f.ishl(start, imm(3))))))
          end
          p.post.each_with_index do |name, i|
            index = @f.iadd(@f.isub(argc, imm(p.post.size)), imm(i))
            if strict
              bind(name, arg_at(argv, index))
            else
              short = @f.icmp("slt", argc, imm(req))
              index = @f.csel(short, imm(p.required.size + i), index)
              bind(name, arg_or_nil(argc, argv, index))
            end
          end
          avail
        end

        # The names of the parameters bound so far.
        #: () -> Array[Symbol]
        def bound_names
          @bound ||= [] #: Array[Symbol]
        end

        # Runs the block, a parameter's default, unless `present`.
        #: (String present) { () -> void } -> void
        def default_only(present)
          miss = @f.label
          done = @f.label
          @f.brif(present, done, miss)
          switch(miss)
          yield
          @f.jump(done)
          switch(done)
        end

        # Binds `v` to the parameter `name`, or to the hidden local that
        # keeps the argument of a pattern. A repeated name (`_`, `_x`) keeps
        # its first binding.
        #: (Hir::param name, String v) -> void
        def bind(name, v)
          name = Hir::Params.local(name)
          return if bound_names.include?(name)

          bound_names << name
          write_local(slot_of(name), 0, v)
        end

        #: (String argv, String index) -> String
        def arg_at(argv, index)
          @f.fetch("i64", @f.iadd(argv, @f.ishl(index, imm(3))))
        end

        #: (String argc, String argv, String index) -> String
        def arg_or_nil(argc, argv, index)
          arg_or_default(argv, index, @f.icmp("slt", index, argc)) { @qnil }
        end

        # `argv[index]` when `present`, else the block's value.
        #: (String argv, String index, String present) { () -> String } -> String
        def arg_or_default(argv, index, present, &) = value_or(present, -> { arg_at(argv, index) }, &)

        # `value` when `present`, else the block's value. A lambda for `value`
        # runs only on its way.
        #: (String present, String | ^() -> String value) { () -> String } -> String
        def value_or(present, value)
          have = @f.label
          miss = @f.label
          merge, (v,) = @f.block(["i64"]) #: [String, [String]]
          @f.brif(present, have, miss)
          switch(have)
          @f.jump(merge, [value.is_a?(Proc) ? value.call : value])
          switch(miss)
          @f.jump(merge, [yield])
          switch(merge)
          v
        end

        # Raises for a required keyword that the call did not give, then for
        # an unknown one unless a `**rest` takes it. For a Hash, the kernel
        # probes it. For a table, the check runs once per table and fills the
        # def's shape cell with each declared keyword's column.
        #: (Hir::Params p, KeywordArgs kw) -> void
        def check_keywords(p, kw)
          required = p.required_keywords
          req_ids, nreq = required.empty? ? [imm(0), imm(0)] : keyword_ids(required)
          ids, n = keyword_ids(p.keywords.map(&:first))
          by_table(kw.table) do |from_table|
            if from_table
              mode = { nokey: 2 }.fetch(p.kwrest, p.kwrest ? 1 : 0)
              checked(kernel("zr_kw_shape", keyword_shape(kw), kw.table, ids, n, req_ids, nreq, imm(mode)))
            else
              checked(kernel("zr_kw_missing", keyword_hash(kw), req_ids, nreq)) unless required.empty?
              checked(kernel("zr_kw_none", keyword_hash(kw))) if p.kwrest == :nokey
              checked(kernel("zr_kw_unknown", keyword_hash(kw), ids, n)) if p.kwrest.nil?
            end
            @qnil
          end
        end

        #: (KeywordArgs kw) -> String
        def keyword_shape(kw) = @f.symbol_value(@f.symbol(kw.shape))

        # Binds each keyword to the value that the call gave, from a Hash by a
        # probe, from a table by its column. An absent one gets its default if
        # that is ready (`Hir::Params.ready?`). Else it gets nil for now, and
        # is one of the rows that this returns: its name, whether the call
        # gave it, and the default to run.
        #: (Hir::Params p, KeywordArgs? kw) -> Array[[Symbol, String, Hir::node]]
        def bind_keywords(p, kw)
          late = [] #: Array[[Symbol, String, Hir::node]]
          return late if kw.nil?

          p.keywords.each_with_index do |(name, default), k|
            v = by_table(kw.table) { |from_table| from_table ? keyword_column(kw, k) : kernel("zr_kw_get", keyword_hash(kw), sym_word(name)) }
            if default
              ready = Hir::Params.ready?(default)
              present = @f.icmp("ne", v, qundef)
              v = value_or(present, v) { ready ? expr(default) : @qnil }
              late << [name, present, default] unless ready
            end
            bind(name, v)
          end
          kwrest = p.kwrest
          bind_keyword_rest(p, kw, kwrest) if kwrest && kwrest != :nokey
          late
        end

        # The value of the `k`th declared keyword in a table call, by its
        # column in the def's shape, or undef.
        #: (KeywordArgs kw, Integer k) -> String
        def keyword_column(kw, k)
          column = @f.fetch("i64", keyword_shape(kw), 8 * (1 + k))
          value_or(@f.icmp("sge", column, imm(0)), -> { arg_at(kw.argv, @f.iadd(kw.count, column)) }) { qundef }
        end

        # Binds the `**name` parameter to the keywords that `p` does not declare.
        #: (Hir::Params p, KeywordArgs kw, Symbol name) -> void
        def bind_keyword_rest(p, kw, name)
          ids, n = keyword_ids(p.keywords.map(&:first))
          rest = by_table(kw.table) do |from_table|
            if from_table
              checked(kernel("zr_kw_rest_tab", kw.table, @f.iadd(kw.argv, @f.ishl(kw.count, imm(3))), ids, n))
            else
              mut = @kw_mut || imm(0)
              checked(kernel(shared_rest?(name) ? "zr_kw_rest_of_mut" : "zr_kw_rest_mut", keyword_hash(kw), ids, n, mut))
            end
          end
          bind(name, rest)
        end

        # The block's value for a table (`tab` not 0) or for a Hash, as the
        # call passed them, merged into one value.
        #: (String tab) { (bool) -> String } -> String
        def by_table(tab)
          table = @f.label
          hashed = @f.label
          merge, (v,) = @f.block(["i64"]) #: [String, [String]]
          @f.brif(@f.icmp("ne", tab, imm(0)), table, hashed)
          switch(table)
          @f.jump(merge, [yield(true)])
          switch(hashed)
          @f.jump(merge, [yield(false)])
          switch(merge)
          v
        end

        # The ids of `names` as a read-only table, and its length.
        #: (Array[Symbol] names) -> [String, String]
        def keyword_ids(names)
          table = @l.keyword_table(names)
          [@f.symbol_value(@f.symbol(table)), imm(names.size)]
        end
      end
    end
  end
end
