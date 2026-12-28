# frozen_string_literal: true

module Zr
  class Lower
    class Function
      # A small def of the unit, inlined at a site that calls it.
      #
      # The site keeps its cell and its class-and-stamp test. On a hit
      # whose direct entry is the def's own body, the body runs here with
      # no frame. Every guard that fails (a cell miss, a different
      # receiver kind, an operator result outside the fixnums, a closed
      # gate) jumps to `bail`: the normal call, which runs the def from
      # its start. So the copy can contain only code with no side
      # effects: reads of parameters, of self's ivars, of readers and type
      # checks, fixnum arithmetic, branches and a return. No call, no
      # store, no allocation. The copy shares the def's cache entries
      # (`site_cell`, `ivar_row`), so a bail that runs the def fills them
      # for the copy's next run.
      #
      # A def whose body is not fully pure can still start with a
      # decision that the copy can make: a pure test with a pure branch
      # (fib's `n < 2 ? n : ...`, ack's `m == 0`), or a guard clause
      # (`return x if test`). The copy returns that branch at the site.
      # All other paths bail to the def's own call, which does the test
      # again. So the leaves of a recursion (half its calls) make no call.
      #
      # Visible effects: the inlined def has no frame, so it raises no
      # SystemStackError and polls one time less at entry. No backtrace
      # is taken inside the copy, because nothing in it raises.
      module Inline
        # @type instance: Function
        # @rbs @f: IR::Function
        # @rbs @l: Lower
        # @rbs @name: String
        # @rbs @qnil: String
        # @rbs @self: String
        # The copy being lowered, or nil (`inline_site`).
        # @rbs @inline: Site?

        # The maximum HIR node count of a candidate's body.
        LIMIT = 24
        # The one-argument sends that a copy handles: an Integer operator
        # on fixnums, identity for BasicObject's `==`/`!=`, a type check,
        # and a `case` branch on a class.
        ARGUED = %i[is_a? kind_of? ===].freeze #: Array[Symbol]
        # The pattern of a reader method's name.
        READER = /\A[a-z_][A-Za-z0-9_]*\z/

        # A copy that runs at a site: the def that it copies (`scope`), the
        # value of each parameter by name, the block that its `return` goes
        # to (`done`; not `exit`, which is Kernel's), and the block that each
        # failed guard goes to.
        # @rbs skip -- typed in sig/zr/lower/function/inline.rbs
        Site = Data.define(:scope, :locals, :done, :bail)

        # The defs of a unit that a site can inline, by name. `all` are the
        # defs in the unit's tree (`each_def`). Each candidate is the only
        # def of its name in the unit, has only required positionals (four at
        # most, the direct entry's shape) and no other local, and has a body
        # that passes `pure?` or `leads?`. A def with a receiver
        # (`def self.x`) is never a candidate, and it also disqualifies its
        # name.
        #: (Array[Hir::Def] all) -> Hash[Symbol, Hir::Def]
        def self.candidates(all)
          defs = all.group_by(&:name)
          out = {} #: Hash[Symbol, Hir::Def]
          defs.each do |name, list|
            d = list.first
            next unless list.size == 1 && d.receiver.nil? && d.params.plain? && d.params.required.size <= DIRECT_ARGS
            next unless d.params.required.all?(Symbol) && d.locals == d.params.required && d.params.block.nil?

            given = d.params.required.size + 1
            out[name] = d if pure?(d.body, [given]) || leads?(d.body, [given])
          end
          out
        end

        # `body` without the Seqs that contain only one statement.
        #: (Hir::node? body) -> Hir::node?
        def self.single(body)
          body.is_a?(Hir::Seq) && body.stmts.size == 1 ? single(body.stmts.first) : body
        end

        # Whether `body` starts with a decision that the copy can make: an
        # `if` with a pure test and a pure branch. It is the whole body, or
        # a guard clause (one branch is a `return`) before the rest.
        #: (Hir::node? body, Array[Integer] count) -> bool
        def self.leads?(body, count)
          body = single(body)
          test = body.is_a?(Hir::Seq) ? body.stmts.first : body
          return false unless test.is_a?(Hir::If) && pure?(test.cond, count)

          arms = [test.yes, test.no].compact
          arms = arms.select { |arm| returns?(arm) } unless test.equal?(body)
          arms.any? { |arm| pure?(arm, count.dup) }
        end

        # Whether `node` ends in a `return`.
        #: (Hir::node node) -> bool
        def self.returns?(node)
          last = node.is_a?(Hir::Seq) ? node.stmts.last : node
          last.is_a?(Hir::Return)
        end

        # Every Def under `node`, at any depth, and whether it is directly in
        # a `class << self` (`singleton`). The walk goes into class bodies,
        # blocks and defs.
        #: (Hir::node? node, ?singleton: bool) { (Hir::Def, bool) -> void } -> void
        def self.each_def(node, singleton: false, &)
          case node
          when Hir::Def
            yield node, singleton
            each_def(node.body, &)
          when Hir::Seq then node.stmts.each { |n| each_def(n, singleton: singleton, &) }
          when Hir::ClassDef, Hir::ModuleDef then each_def(node.body, &)
          when Hir::SingletonClassDef then each_def(node.body, singleton: true, &)
          when Hir::If
            each_def(node.cond, singleton: singleton, &)
            each_def(node.yes, singleton: singleton, &) if node.yes
            each_def(node.no, singleton: singleton, &) if node.no
          when Hir::While
            each_def(node.cond, singleton: singleton, &)
            each_def(node.body, singleton: singleton, &)
          when Hir::Send
            each_def(node.recv, singleton: singleton, &) if node.recv
            node.args.each { |a| each_def(a, singleton: singleton, &) }
            each_def(node.block.body, singleton: singleton, &) if node.block.is_a?(Hir::Block)
          when Hir::Begin
            each_def(node.body, singleton: singleton, &) if node.body
          end
        end

        # Whether a copy can lower `node`. Adds its node count to `count`
        # (a one-element Array with the running total).
        #: (Hir::node? node, Array[Integer] count) -> bool
        def self.pure?(node, count)
          return false if (count[0] += 1) > LIMIT

          case node
          when Hir::Seq then node.stmts.all? { |n| pure?(n, count) }
          when Hir::If then pure?(node.cond, count) && (node.yes.nil? || pure?(node.yes, count)) && (node.no.nil? || pure?(node.no, count))
          when Hir::And, Hir::Or then pure?(node.left, count) && pure?(node.right, count)
          when Hir::Not then pure?(node.value, count)
          when Hir::Return then node.value.nil? || pure?(node.value, count)
          when Hir::Literal then immediate_literal?(node.value)
          when Hir::SelfRef, Hir::IvarRead then true
          when Hir::Local then node.depth.zero?
          when Hir::Send then pure_send?(node, count)
          else false
          end
        end

        #: (Hir::literal v) -> bool
        def self.immediate_literal?(v)
          case v
          when Integer then v.bit_length < 63
          when Float then flonum?(v)
          when Symbol, nil, true, false then true
          else false
          end
        end

        # Whether the double `v` is a flonum (`Expressions#flonum_word`).
        #: (Float v) -> bool
        def self.flonum?(v)
          b = [v].pack("E").unpack1("Q<") #: Integer
          top = (b >> 60) & 7
          b.zero? || (b != 0x3000000000000000 && (top == 3 || top == 4))
        end

        # A send with an explicit receiver and no block, keywords, splat or
        # refinement: a reader or `nil?` with no argument, or one of the
        # ARGUED forms.
        #: (Hir::Send node, Array[Integer] count) -> bool
        def self.pure_send?(node, count)
          return false if node.recv.nil? || node.vcall || node.block || node.kwargs || node.safe || node.interp || node.using || node.write
          return false unless pure?(node.recv, count) && node.args.all? { |a| !a.is_a?(Hir::Splat) && pure?(a, count) }

          case node.args.size
          when 0 then node.name == :nil? || node.name.match?(READER)
          when 1 then Sends::OPS.key?(node.name) || ARGUED.include?(node.name)
          else false
          end
        end

        private

        # The def that the call `node` can inline, if the site permits it:
        # the def's argument count, no block, no keywords, no splat, no
        # `using`, not traced (a trace sees every frame), and not in the
        # core (its sends have their own modes).
        #: (Hir::Send node) -> Hir::Def?
        def inline_candidate(node)
          return nil if traced? || @l.internal? || node.block || node.kwargs || node.using || node.args.any?(Hir::Splat)

          d = @l.inline_def(node.name)
          d if d && d.params.required.size == node.args.size
        end

        # The site of the copy being lowered. The `spec` methods run only
        # while a copy is lowered (`inline_body`).
        #: () -> Site
        def inline_site = @inline || raise("no inline copy is being lowered")

        # The copy of `d`'s body at the site, with `recv` as its self and
        # `given` as its parameters. Every guard that fails jumps to
        # `bail`. Returns the body's value.
        #: (Hir::Def d, String recv, Array[String] given, String bail) -> String
        def inline_body(d, recv, given, bail)
          exit, (result,) = @f.block(["i64"]) #: [String, [String]]
          saved_self = @self
          saved_site = @inline
          @self = recv
          @inline = Site.new(d, d.params.required.zip(given).to_h, exit, bail)
          v = spec_leading(d.body)
          @f.jump(exit, [v]) unless @f.terminated?
          @self = saved_self
          @inline = saved_site
          switch(exit)
          result
        end

        # The copy of a candidate's body: a pure body in full, or the
        # leading test (`leads?`). Its branches and later statements are
        # copied if pure, else they bail.
        #: (Hir::node? body) -> String
        def spec_leading(body)
          return spec(body) if Inline.pure?(body, [0])

          body = Inline.single(body)
          case body
          when Hir::If then spec_branch(body)
          when Hir::Seq then spec_seq(body)
          else @l.refuse(body, "#{body.class.name} is not a leading test")
          end
        end

        # The value of `node` in the copy: `expr` for the nodes that pass
        # `pure?`, with each miss a jump to the bail block. Code that the
        # copy cannot run (a branch of a leading test that calls, or the
        # rest after a guard clause) is only a bail.
        #: (Hir::node? node) -> String
        def spec(node)
          unless Inline.pure?(node, [0])
            @f.jump(inline_site.bail)
            return @qnil
          end

          case node
          when Hir::Seq then spec_seq(node)
          when Hir::If then spec_branch(node)
          when Hir::And, Hir::Or then spec_logical(node)
          when Hir::Not then spec_negate(node)
          when Hir::Return then spec_return(node)
          when Hir::Literal then literal(node)
          when Hir::SelfRef then @self
          when Hir::Local then inline_site.locals.fetch(node.name)
          when Hir::IvarRead then spec_ivar_read(node)
          when Hir::Send then spec_send(node)
          else @l.refuse(node, "#{node.class.name.split("::").last} is not inlined")
          end
        end

        #: (Hir::Seq node) -> String
        def spec_seq(node)
          v = @qnil
          node.stmts.each do |n|
            v = spec(n)
            break if @f.terminated?
          end
          v
        end

        # A comparison of two fixnums branches on the comparison, as
        # `Sends#relation_jump` does. `==` and `!=` of other values are
        # identity tests (if the def's cell permits), tested as a value.
        #: (Hir::node node, String yes, String no) -> void
        def spec_jump_if(node, yes, no)
          case node
          when Hir::And, Hir::Or
            rest = @f.label
            node.is_a?(Hir::And) ? spec_jump_if(node.left, rest, no) : spec_jump_if(node.left, yes, rest)
            switch(rest)
            spec_jump_if(node.right, yes, no)
          else
            return spec_relation_jump(node, yes, no) if node.is_a?(Hir::Send) && spec_relation?(node)

            v = spec(node)
            @f.brif(truthy(v), yes, no) unless @f.terminated?
          end
        end

        #: (Hir::Send node) -> bool
        def spec_relation?(node)
          Sends::RELATIONS.key?(node.name) && node.args.size == 1 && Inline.pure?(node, [0])
        end

        #: (Hir::Send node, String yes, String no) -> void
        def spec_relation_jump(node, yes, no)
          recv = spec(node.recv)
          arg = spec(node.args[0])
          fixnums = @f.label
          rest = @f.label
          @f.brif(@f.band(fixnums?(recv, arg), gate_clear(Sends::OPS.fetch(node.name))), fixnums, rest)
          switch(fixnums)
          @f.brif(@f.icmp(Sends::RELATIONS.fetch(node.name), recv, arg), yes, no)
          switch(rest)
          return @f.jump(inline_site.bail) unless %i[== !=].include?(node.name)

          merge, (v,) = @f.block(["i64"]) #: [String, [String]]
          spec_identity(node, recv, arg, merge)
          switch(merge)
          @f.brif(truthy(v), yes, no)
        end

        #: (Hir::If node) -> String
        def spec_branch(node)
          then_b = @f.label
          else_b = @f.label
          merge, (result,) = @f.block(["i64"]) #: [String, [String]]
          spec_jump_if(node.cond, then_b, else_b)
          switch(then_b)
          v = node.yes ? spec(node.yes) : @qnil
          @f.jump(merge, [v]) unless @f.terminated?
          switch(else_b, open: !@f.terminated?)
          v = node.no ? spec(node.no) : @qnil
          @f.jump(merge, [v]) unless @f.terminated?
          switch(merge)
          result
        end

        #: (Hir::And | Hir::Or node) -> String
        def spec_logical(node)
          left = spec(node.left)
          rest = @f.label
          skip = @f.label
          merge, (result,) = @f.block(["i64"]) #: [String, [String]]
          cond = truthy(left)
          node.is_a?(Hir::And) ? @f.brif(cond, rest, skip) : @f.brif(cond, skip, rest)
          switch(skip)
          @f.jump(merge, [left])
          switch(rest)
          right = spec(node.right)
          @f.jump(merge, [right]) unless @f.terminated?
          switch(merge)
          result
        end

        # `!v` for nil, true and false under GATE_NOT (`Sends#negate`).
        # All other receivers bail.
        #: (Hir::Not node) -> String
        def spec_negate(node)
          v = spec(node.value)
          go = @f.label
          boolean = @f.icmp("eq", @f.bor(v, imm(28)), imm(28))
          @f.brif(@f.band(boolean, gate_clear("GATE_NOT")), go, inline_site.bail)
          switch(go)
          @f.csel(truthy(v), imm(@l.const("QFALSE")), imm(@l.const("QTRUE")))
        end

        #: (Hir::Return node) -> String
        def spec_return(node)
          v = node.value ? spec(node.value) : @qnil
          @f.jump(inline_site.done, [v]) unless @f.terminated?
          @qnil
        end

        # `@name` of the copy's self, through the def's own cache entry.
        #: (Hir::IvarRead node) -> String
        def spec_ivar_read(node) = ivar_value(ivar_place(node.name), inline_site.bail)

        #: (Hir::Send node) -> String
        def spec_send(node)
          recv = spec(node.recv)
          args = node.args.map { |a| spec(a) }
          merge, (result,) = @f.block(["i64"]) #: [String, [String]]
          case node.args.size
          when 0 then node.name == :nil? ? spec_nil_p(recv, merge) : spec_reader(node, recv, merge)
          when 1 then spec_argued(node, recv, args[0], merge)
          end
          switch(merge)
          result
        end

        # `recv.nil?` under GATE_NIL_P: nil, or a ranked class (a class
        # under Object, where Kernel's `nil?` applies).
        #: (String recv, String merge) -> void
        def spec_nil_p(recv, merge)
          is_nil = @f.label
          not_nil = @f.label
          ranked = @f.label
          @f.brif(gate_clear("GATE_NIL_P"), is_nil, inline_site.bail)
          switch(is_nil)
          @f.brif(@f.icmp("eq", recv, @qnil), not_nil, ranked)
          switch(not_nil)
          @f.jump(merge, [imm(@l.const("QTRUE"))])
          switch(ranked)
          answer = @f.label
          @f.brif(ranked?(class_of(recv)), answer, inline_site.bail)
          switch(answer)
          @f.jump(merge, [imm(@l.const("QFALSE"))])
        end

        # A reader through the def's own cell. If the receiver is a cell
        # whose class the cell has at the site stamp, with the form of a
        # reader or of a struct member's reader, read the ivar or the member
        # inline. All other cases bail.
        #: (Hir::Send node, String recv, String merge) -> void
        def spec_reader(node, recv, merge)
          cc = site_cache(node, "ic", "CallCache")
          cell = @l.layout("CallCache")
          heap = @f.label
          hit = @f.label
          formed = @f.label
          @f.brif(cellp(recv), heap, inline_site.bail)
          switch(heap)
          klass = @f.fetch("i64", recv, off(@l.layout("RBasic"), "klass"))
          @f.brif(cell_hit(cc, klass), hit, inline_site.bail)
          switch(hit)
          held = @f.fetch("i64", cc, off(cell, "form"))
          member = @f.label
          struct = @f.label
          site = CallSite.new(node: node, cc: cc, recv: recv, entry: @f.fetch("i64", cc, off(cell, "entry")), argv: nil, merge: merge)
          @f.brif(@f.icmp("eq", held, imm(@l.const("FORM_READER"))), formed, member)
          switch(formed)
          accessor_in_place(:reader, site, inline_site.bail)
          switch(member)
          @f.brif(struct_member?(:reader, held), struct, inline_site.bail)
          switch(struct)
          member_in_place(:reader, site)
        end

        # An operator on two fixnums under its gate. `==` and `!=` by
        # identity if the def's own cell has BasicObject's methods. A type
        # check by the classes. All other cases bail.
        #: (Hir::Send node, String recv, String arg, String merge) -> void
        def spec_argued(node, recv, arg, merge)
          op = node.name
          if Sends::OPS.key?(op)
            fixnums = @f.label
            rest = @f.label
            both = @f.icmp("ne", @f.band(@f.band(recv, arg), imm(1)), imm(0))
            @f.brif(@f.band(both, gate_clear(Sends::OPS.fetch(op))), fixnums, rest)
            switch(fixnums)
            @f.jump(merge, [fast_path(op, recv, arg, inline_site.bail)])
            switch(rest)
            return spec_identity(node, recv, arg, merge) if %i[== !=].include?(op)

            @f.jump(inline_site.bail)
          elsif op == :===
            spec_mod_eqq(node, recv, arg, merge)
          else
            gated = @f.label
            @f.brif(gate_clear("GATE_IS_A"), gated, inline_site.bail)
            switch(gated)
            is_a_in_place(class_of(recv), arg, merge, inline_site.bail)
          end
        end

        # `Mod === x` through the def's own cell, if the cell has
        # Module#=== and the receiver is a ranked class.
        #: (Hir::Send node, String recv, String arg, String merge) -> void
        def spec_mod_eqq(node, recv, arg, merge)
          cc = site_cache(node, "ic", "CallCache")
          cell = @l.layout("CallCache")
          heap = @f.label
          hit = @f.label
          formed = @f.label
          @f.brif(cellp(recv), heap, inline_site.bail)
          switch(heap)
          @f.brif(cell_hit(cc, @f.fetch("i64", recv, off(@l.layout("RBasic"), "klass"))), hit, inline_site.bail)
          switch(hit)
          held = @f.icmp("eq", @f.fetch("i64", cc, off(cell, "form")), imm(@l.const("FORM_MOD_EQQ")))
          @f.brif(@f.band(held, ranked?(recv)), formed, inline_site.bail)
          switch(formed)
          is_a_in_place(class_of(arg), recv, merge, inline_site.bail)
        end

        #: (Hir::Send node, String recv, String arg, String merge) -> void
        def spec_identity(node, recv, arg, merge)
          cc = site_cache(node, "ic", "CallCache")
          cell = @l.layout("CallCache")
          hit = @f.label
          formed = @f.label
          @f.brif(cell_hit(cc, class_of(recv)), hit, inline_site.bail)
          switch(hit)
          form = node.name == :== ? "FORM_EQ" : "FORM_NE"
          @f.brif(@f.icmp("eq", @f.fetch("i64", cc, off(cell, "form")), imm(@l.const(form))), formed, inline_site.bail)
          switch(formed)
          @f.jump(merge, [ruby_bool(@f.icmp(node.name == :== ? "eq" : "ne", recv, arg))])
        end

        # Whether the cell `cc` has `klass` at the site stamp.
        #: (String cc, String klass) -> String
        def cell_hit(cc, klass)
          cell = @l.layout("CallCache")
          @f.band(@f.icmp("eq", klass, @f.fetch("i64", cc, off(cell, "klass"))),
                  @f.icmp("eq", @f.fetch("i64", cc, off(cell, "stamp")), @f.fetch("i64", static("site_stamp"))))
        end

        # Whether `v` is a cell: a pointer past the special constants.
        #: (String v) -> String
        def cellp(v)
          @f.band(@f.icmp("eq", @f.band(v, imm(7)), imm(0)), @f.icmp("ugt", v, @qnil))
        end
      end
    end
  end
end
