# frozen_string_literal: true

module Zr
  class Lower
    class Function
      # The instance variables of self (`@name`, `@name = v`), and those of
      # another object that an accessor's site reads or writes in place.
      #
      # A plain object has its values in its cell, and the number of its
      # shape in its header (lib/zr/runtime/kernel/shape.rb). A function has
      # one cache entry for all its reads and writes (`SelfCache`): the
      # shape of the last self, and the place of each name in an object of
      # that shape. So the code of a function compares the shape of self
      # one time, and each read is then a load of the place and a load of
      # the value. When the shape is a different one, the kernel does the
      # read or the write, and gives the entry the new shape.
      #
      # In an `initialize`, most writes give a new object one more name, so
      # its shape changes at each. A run of such writes has an entry of its
      # own (`IvarStore`), with the header that the object had before them
      # and what they add to it. One comparison of the header proves that
      # the object is young, not frozen, and has room for the values.
      module Ivars
        # @type instance: Function
        # @rbs @body: Hir::node?
        # @rbs @def: Hir::owner?
        # @rbs @f: IR::Function
        # @rbs @inline: Inline::Site?
        # @rbs @inline_scope: Iterators::InlineScope?
        # @rbs @l: Lower
        # @rbs @loops: Array[Loop]
        # @rbs @outer: Function | Outer | nil
        # @rbs @qnil: String
        # @rbs @rec: String
        # @rbs @self: String

        # The rows of one cache entry. A function with more names has more
        # entries, so a new shape does not fill the places of a hundred
        # names for a read of one.
        ROWS = 15

        # Where a function finds an instance variable of self: the address of
        # its cache entry, the row in it, and the name.
        # @rbs skip -- typed in sig/zr/lower/function/ivars.rbs
        Place = Data.define(:cell, :row, :name)

        # Whether the write `b` goes into the run of the write `a`, which is
        # directly before it.
        #: (Hir::node? a, Hir::node? b) -> bool
        def self.joins?(a, b)
          a.is_a?(Hir::IvarWrite) && b.is_a?(Hir::IvarWrite) && quiet?(b.value)
        end

        # The runs in `stmts`, statements that `joins?` puts together. A name
        # is in a run one time, because a run gives an object its names one
        # after the other.
        #: (Array[untyped] stmts) -> Array[untyped]
        def self.joined(stmts)
          return stmts if stmts.size == 1

          runs = [] #: Array[Array[untyped]]
          stmts.each do |s|
            runs << [] if runs.empty? || runs.last.any? { |write| write.name == s.name }
            runs.last << s
          end
          runs.map { |run| run.size == 1 ? run[0] : Hir::IvarRun.new(run, run[0].line) }
        end

        # Whether the evaluation of `node` runs no code of the program and
        # reads no instance variable: a literal, self, a local, or a new
        # Array or Hash of these.
        #: (Hir::node? node) -> bool
        def self.quiet?(node)
          case node
          when Hir::Literal, Hir::SelfRef, Hir::Local then true
          when Hir::FrozenString then node.shared == true
          when Hir::ArrayLit then node.elements.all? { |e| quiet?(e) }
          when Hir::HashLit then node.pairs.each_slice(2).all? { |k, v| k.is_a?(Hir::Literal) && !k.value.is_a?(String) && quiet?(v) }
          else false
          end
        end

        # Whether `node` is `quiet?` and makes no object, so its value is
        # still the same, and still in use, after any other `quiet?` one.
        #: (Hir::node? node) -> bool
        def self.leaf?(node)
          case node
          when Hir::Literal then Inline.immediate_literal?(node.value)
          when Hir::SelfRef, Hir::Local then true
          else false
          end
        end

        # What self is in this scope: `:object`, an instance of a program's
        # class; `:class`, a class or a module, in a `def self.x`, in a def
        # of a `class << self`, and in their blocks; or `:body`, the class
        # that a class body runs in, one time. It is only a guess, which
        # decides what the code does itself. In a body, the kernel does it
        # all.
        #: () -> Symbol
        def self_kind
          copied = @inline&.scope
          return @l.singleton_def?(copied) ? :class : :object if copied

          d = @def
          case kind
          when :class, :module, :sclass then :body
          when :def then d.is_a?(Hir::Def) && (d.receiver || @l.singleton_def?(d)) ? :class : :object
          when :block then (up = @outer).is_a?(Function) && up.self_kind == :class ? :class : :object
          else :object
          end
        end
        protected :self_kind

        private

        # `body`, the body of an `initialize`, with each run of writes of
        # instance variables as one `Hir::IvarRun`. The first value of a run
        # can be any expression. No code of the program can run while the
        # others are evaluated (`quiet?`), so nothing can see that they are
        # evaluated before the first write.
        #: (Hir::node? body) -> Hir::node?
        def ivar_runs(body)
          case body
          when Hir::Seq
            runs = body.stmts.map { |s| ivar_runs(s) }.chunk_while { |a, b| Ivars.joins?(a, b) }
            @l.noted(Hir::Seq.new(runs.flat_map { |run| Ivars.joined(run) }, body.line), body)
          when Hir::If then @l.noted(Hir::If.new(body.cond, ivar_runs(body.yes), ivar_runs(body.no), body.line), body)
          else body
          end
        end

        # `@name`: nil when self does not have it.
        #: (Hir::IvarRead node) -> String
        def ivar_read(node)
          return checked(kernel("zr_ivar_get", @self, sym_word(ivar_name(node.name)))) if self_kind == :body || one_time?

          place = ivar_place(node.name)
          slow = @f.cold(@f.label)
          merge, (v,) = @f.block(["i64"]) #: [String, [String]]
          @f.jump(merge, [ivar_value(place, slow)])
          switch(slow)
          @f.jump(merge, [checked(kernel("zr_self_ivar_get", @self, sym_word(place.name), place.cell, imm(place.row)))])
          switch(merge)
          v
        end

        # The value of the instance variable at `place`, read in place. All
        # that this cannot decide goes to `slow`.
        #: (Place place, String slow) -> String
        def ivar_value(place, slow)
          self_cell(slow)
          if self_kind == :class
            row = class_ivar_row(place, slow, writing: false)
            return @f.fetch("i64", row, off(@l.layout("IvEntry"), "value"), region: :malloc)
          end

          same_shape(@self, place.cell, slow)
          field_value(@self, ivar_offset(place), slow)
        end

        # `@name = v`: the kernel does the write for a new name, for a self
        # that is frozen, and for one of another shape. It raises for a
        # frozen one at this line.
        #: (Hir::IvarWrite node, String v) -> String
        def ivar_write(node, v)
          at_node(node)
          return checked(kernel("zr_ivar_set", @self, sym_word(ivar_name(node.name)), v)) if self_kind == :body || one_time?
          return ivar_run_write([node], [v]) if initializes?

          place = ivar_place(node.name)
          slow = @f.cold(@f.label)
          done = @f.label
          self_cell(slow)
          if self_kind == :class
            row = class_ivar_row(place, slow, writing: true)
            @f.store(v, row, off(@l.layout("IvEntry"), "value"), region: :malloc)
            cell_barrier(@self, v)
          else
            same_shape(@self, place.cell, slow)
            field_write(@self, ivar_offset(place), v, slow)
          end
          @f.jump(done)
          switch(slow)
          checked(kernel("zr_self_ivar_set", @self, sym_word(place.name), v, place.cell, imm(place.row)))
          @f.jump(done)
          switch(done)
          v
        end

        # `defined?(@name)` as a condition.
        #: (Symbol name) -> String
        def ivar_defined(name)
          return truth(checked(kernel("zr_ivar_defined", @self, sym_word(ivar_name(name))))) unless self_kind == :object

          place = ivar_place(name)
          slow = @f.cold(@f.label)
          known = @f.label
          have, (set,) = @f.block(["i8"]) #: [String, [String]]
          self_cell(slow)
          same_shape(@self, place.cell, slow)
          offset = ivar_offset(place)
          @f.brif(@f.icmp("eq", offset, @f.iconst("i32", 0)), slow, known)
          switch(known)
          @f.jump(have, [@f.icmp("ne", offset, @f.iconst("i32", @l.const("IVAR_UNSET")))])
          switch(slow)
          @f.jump(have, [truth(kernel("zr_self_ivar_defined", @self, sym_word(place.name), place.cell, imm(place.row)))])
          switch(have)
          set
        end

        # What the core library keeps in an object, as the C of CRuby does in
        # fields. `zr_state_set` also writes to a frozen object.
        HIDDEN_STATE = %i[zr_hidden_get zr_hidden_set zr_state_set].freeze #: Array[Symbol]

        # Whether a `Primitive` call reads or writes such state by a name in
        # the source.
        #: (Hir::Send node) -> bool
        def hidden_state?(node)
          name = node.args[1]
          HIDDEN_STATE.include?(node.name) && name.is_a?(Hir::Literal) && name.value.is_a?(Symbol) && node.block.nil? && node.kwargs.nil?
        end

        # The call in place, as for an instance variable: self's is in the
        # cache entry of the function, and another object's in one that the
        # site has. So has a name of self with an `@`, because `ivar_name`
        # would take away.
        #: (Hir::Send node) -> String
        def hidden_state(node)
          obj = node.args.fetch(0)
          name = node.args.fetch(1) #: Hir::Literal
          id = name.value #: Symbol
          value = node.args[2]
          if obj.is_a?(Hir::SelfRef) && node.name != :zr_state_set && !id.start_with?("@")
            return ivar_read(@l.noted(Hir::IvarRead.new(id, node.line), node)) if value.nil?

            return ivar_write(@l.noted(Hir::IvarWrite.new(id, value, node.line), node), expr(value))
          end
          staged([obj, value].compact) do |_, base|
            at_node(node)
            owner = @f.fetch("i64", @rec, value_offset(base))
            next hidden_read(owner, id) if value.nil?

            hidden_write(owner, id, @f.fetch("i64", @rec, value_offset(base + 1)), frozen: node.name == :zr_state_set)
          end
        end

        #: (String obj, Symbol id) -> String
        def hidden_read(obj, id)
          place = cache("ic", "IvarCache")
          slow = @f.cold(@f.label)
          cell = @f.label
          merge, (v,) = @f.block(["i64"]) #: [String, [String]]
          @f.brif(cellp(obj), cell, slow)
          switch(cell)
          same_shape(obj, place, slow)
          @f.jump(merge, [field_value(obj, @f.fetch("i32", place, off(@l.layout("IvarCache"), "offset"), region: :sites), slow)])
          switch(slow)
          @f.jump(merge, [checked(kernel("zr_ivar_get_placed", obj, sym_word(id), place))])
          switch(merge)
          v
        end

        # `frozen` tells whether a frozen object takes the write too.
        #: (String obj, Symbol id, String v, frozen: bool) -> String
        def hidden_write(obj, id, v, frozen:)
          place = cache("ic", "IvarCache")
          slow = @f.cold(@f.label)
          cell = @f.label
          set = @f.label
          done = @f.label
          @f.brif(cellp(obj), cell, slow)
          switch(cell)
          same_shape(obj, place, slow)
          offset = @f.fetch("i32", place, off(@l.layout("IvarCache"), "offset"), region: :sites)
          @f.brif(@f.icmp("ugt", offset, @f.iconst("i32", @l.const("IVAR_UNSET"))), set, slow)
          switch(set)
          flags = frozen ? header(obj) : writable(obj, slow)
          @f.store(v, @f.iadd(obj, @f.uextend("i64", offset)), 0, region: :fields)
          cell_barrier(obj, v, flags)
          @f.jump(done)
          switch(slow)
          checked(kernel(frozen ? "zr_state_put" : "zr_ivar_set_cached", obj, sym_word(id), v, place))
          @f.jump(done)
          switch(done)
          v
        end

        # The writes of a run (`ivar_runs`), and the value of the last one.
        # A value that is a new object stays in a slot of the record until
        # the writes are done.
        #: (Hir::IvarRun node) -> String
        def ivar_run(node)
          # A local that is a double becomes an object when it is read.
          held = node.writes.map(&:value).reject { |v| Ivars.leaf?(v) && plain_read?(v, false) }
          base = reserve(held.size)
          held.each_with_index { |v, i| @f.store(expr(v), @rec, value_offset(base + i)) unless @f.terminated? }
          return @qnil if @f.terminated?

          slots = held.each_index.map { |i| @f.fetch("i64", @rec, value_offset(base + i)) }
          values = node.writes.map { |w| held.any? { |v| v.equal?(w.value) } ? slots.shift : expr(w.value) }
          at_node(node.writes[0])
          v = ivar_run_write(node.writes, values)
          release(base)
          v
        end

        # Whether this place in the code runs at most one time for each new
        # object: in an `initialize`, not in a loop.
        #: () -> bool
        def initializes?
          d = @def
          d.is_a?(Hir::Def) && d.name == :initialize && @loops.empty? && @inline_scope.nil? && self_kind == :object
        end

        # Writes `values` to the instance variables that `writes` name, one
        # after the other. Returns the last value.
        #: (Array[Hir::IvarWrite] writes, Array[String] values) -> String
        def ivar_run_write(writes, values)
          entry = @l.layout("IvarStore")
          store = cache("is", "IvarStore")
          hit = @f.label
          slow = @f.cold(@f.label)
          done = @f.label
          self_cell(slow)
          flags = header(@self)
          changed = @f.isub(flags, @f.fetch("i64", store, off(entry, "flags")))
          @f.brif(@f.icmp("eq", @f.band(changed, imm(~@l.const("OBJ_SLOT_MASK"))), imm(0)), hit, slow)
          switch(hit)
          at = @f.iadd(@self, @f.fetch("i64", store, off(entry, "offset")))
          values.each_with_index { |v, i| @f.store(v, at, 8 * i, region: :fields) }
          @f.store(@f.iadd(flags, @f.fetch("i64", store, off(entry, "delta"))), @self, off(@l.layout("RBasic"), "flags"), region: :heap)
          @f.jump(done)
          switch(slow)
          argv = @f.stack_addr(@f.slot(8 * values.size))
          values.each_with_index { |v, i| @f.store(v, argv, 8 * i) }
          ids = @l.keyword_table([writes.size, *writes.map { |w| ivar_name(w.name) }])
          checked(kernel("zr_ivars_init", @self, argv, @f.symbol_value(@f.symbol(ids)), store))
          @f.jump(done)
          switch(done)
          values.fetch(-1)
        end

        # Goes on with a self that is a cell. A special constant goes to
        # `slow`.
        #: (String slow) -> void
        def self_cell(slow)
          cell = @f.label
          @f.brif(cellp(@self), cell, slow)
          switch(cell)
        end

        # Goes on with an object `obj` of the shape in the cache entry `at`.
        # An object with any other shape, or of a kind that has none, goes to
        # `slow`.
        #: (String obj, String at, String slow) -> void
        def same_shape(obj, at, slow)
          same = @f.label
          shape = @f.fetch("i32", obj, off(@l.layout("RBasic"), "flags") + 4, region: :heap)
          @f.brif(@f.icmp("eq", shape, @f.fetch("i32", at, off(@l.layout("IvarCache"), "shape"), region: :sites)), same, slow)
          switch(same)
        end

        # The value of `obj` at the place `offset`: nil for IVAR_UNSET, an
        # instance variable that the object does not have. A place that the
        # cache entry does not know is 0, and goes to `slow`.
        #: (String obj, String offset, String slow) -> String
        def field_value(obj, offset, slow)
          have, (v,) = @f.block(["i64"]) #: [String, [String]]
          set = @f.label
          other = @f.cold(@f.label)
          unset = @f.cold(@f.label)
          @f.brif(@f.icmp("ugt", offset, @f.iconst("i32", @l.const("IVAR_UNSET"))), set, other)
          switch(set)
          @f.jump(have, [@f.fetch("i64", @f.iadd(obj, @f.uextend("i64", offset)), 0, region: :fields)])
          switch(other)
          @f.brif(@f.icmp("eq", offset, @f.iconst("i32", 0)), slow, unset)
          switch(unset)
          @f.jump(have, [@qnil])
          switch(have)
          v
        end

        # Writes `v` to the value of `obj` at the place `offset`. A name that
        # the object does not have, and an object that is frozen, go to
        # `slow`.
        #: (String obj, String offset, String v, String slow) -> void
        def field_write(obj, offset, v, slow)
          set = @f.label
          @f.brif(@f.icmp("ugt", offset, @f.iconst("i32", @l.const("IVAR_UNSET"))), set, slow)
          switch(set)
          flags = writable(obj, slow)
          @f.store(v, @f.iadd(obj, @f.uextend("i64", offset)), 0, region: :fields)
          cell_barrier(obj, v, flags)
        end

        # Goes on with an object `obj` that a program may write, and returns
        # its header. A frozen or shareable one goes to `slow`.
        #: (String obj, String slow) -> String
        def writable(obj, slow)
          open = @f.label
          flags = header(obj)
          @f.brif(@f.icmp("eq", @f.band(flags, imm(@l.const("FL_FREEZE") | @l.const("FL_SHAREABLE"))), imm(0)), open, slow)
          switch(open)
          flags
        end

        # The header of the cell `obj`.
        #: (String obj) -> String
        def header(obj) = @f.fetch("i64", obj, off(@l.layout("RBasic"), "flags"), region: :heap)

        # The class of the cell `obj`: its singleton class, if it has one.
        #: (String obj) -> String
        def class_word(obj) = @f.fetch("i64", obj, off(@l.layout("RBasic"), "klass"), region: :heap)

        # The place of `@name` of this scope's self. An inlined copy of a def
        # (`Inline`) has the def's.
        #: (Symbol name) -> Place
        def ivar_place(name)
          name = ivar_name(name)
          cell, row = @l.ivar_row(@inline&.scope || @def || self, name)
          Place.new(@f.symbol_value(@f.symbol(cell)), row, name)
        end

        # The word in the row of `place`: the offset of the value, or its
        # index in a class's table.
        #: (Place place) -> String
        def ivar_offset(place)
          row = @l.layout("SelfIvar")
          @f.fetch("i32", place.cell, @l.layout("SelfCache").size + (place.row * row.size) + off(row, "offset"), region: :sites)
        end

        # The entry of `place` in the table of self, a class or a module,
        # while no ractor has started (GATE_RACTOR; the kernel applies the
        # rules of the ractors), and self is not frozen when `writing`. The
        # cache entry has only a guess of the index, so this compares the
        # name.
        #: (Place place, String slow, writing: bool) -> String
        def class_ivar_row(place, slow, writing:)
          table = @l.layout("IvTab")
          entry = @l.layout("IvEntry")
          classy = @f.label
          indexed = @f.label
          hit = @f.label
          # T_CLASS and T_MODULE differ in one bit.
          mask = (@l.const("T_MASK") & ~1) | (writing ? @l.const("FL_FREEZE") | @l.const("FL_SHAREABLE") : 0)
          kind = @f.icmp("eq", @f.band(header(@self), imm(mask)), imm(@l.const("T_CLASS")))
          @f.brif(@f.band(kind, gate_test(["GATE_RACTOR"])), classy, slow)
          switch(classy)
          t = @f.iadd(@f.fetch("i64", @self, off(@l.layout("RClass"), "ext"), region: :heap), imm(off(@l.layout("ClassExt"), "iv")))
          i = @f.uextend("i64", ivar_offset(place))
          @f.brif(@f.icmp("ult", i, @f.fetch("i64", t, off(table, "len"), region: :malloc)), indexed, slow)
          switch(indexed)
          row = @f.iadd(@f.fetch("i64", t, off(table, "rows"), region: :malloc), @f.ishl(i, imm(Math.log2(entry.size).to_i)))
          @f.brif(@f.icmp("eq", @f.fetch("i64", row, off(entry, "id"), region: :malloc), sym_word(place.name)), hit, slow)
          switch(hit)
          row
        end
      end
    end
  end
end
