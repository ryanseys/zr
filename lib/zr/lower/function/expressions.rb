# frozen_string_literal: true

module Zr
  class Lower
    class Function
      # The Value of each HIR node, in a register. A caller that keeps it
      # across a call stores it in the record first.
      # @rbs module-self: Function
      module Expressions
        # @rbs @cref: String
        # @rbs @f: IR::Function
        # @rbs @lent: Hash[Hir::HashLit, Hir::Send | Hir::Super | Hir::Yield]?
        # @rbs @l: Lower
        # @rbs @name: String
        # @rbs @qnil: String
        # @rbs @rec: String
        # @rbs @self: String
        # @rbs @sp: Integer

        private

        #: (Hir::node? node) -> String
        def expr(node)
          case node
          when Hir::Seq then seq(node) { |last| expr(last) }
          when Hir::Trace then trace_line(node)
          when Hir::Cover then cover_branch(node)
          when Hir::Literal then literal(node)
          when Hir::PathLiteral then kernel("zr_path_str", literal(node.literal))
          when Hir::SelfRef then @self
          when Hir::Core then kernel("zr_core_class", sym_word(node.name))
          when Hir::Once then once(node)
          when Hir::Send then call(node)
          when Hir::Local then read_local(slot_at(node), node.depth, node.name)
          when Hir::Assign then assign(node)
          when Hir::MultiAssign then multi_assign(node)
          when Hir::Yield then yield_block(node)
          when Hir::Super then super_call(node)
          when Hir::Lambda then lambda_literal(node)
          when Hir::ZSuper then zsuper(node)
          when Hir::Break then jump_out(node, :break)
          when Hir::Next then jump_out(node, :next)
          when Hir::Return then return_from(node)
          when Hir::Require then require_unit(node)
          when Hir::Using then using_row(node)
          when Hir::UsingDefaults
            node.rows.each { |id, from| kernel("zr_using_default", imm(id), imm(from)) }
            @qnil
          when Hir::Activations
            kernel("zr_activations_reserve", imm(node.count))
            @qnil
          when Hir::Stop then checked(kernel("zr_unloadable", shared_literal(node.what)))
          when Hir::ExtInit then ext_init(node)
          when Hir::Autoload then autoload_unit(node)
          when Hir::Def then define_method(node)
          when Hir::ClassDef, Hir::ModuleDef then class_body(node)
          when Hir::SingletonClassDef then singleton_class_body(node)
          when Hir::ConstRead then const_read(node)
          when Hir::ConstWrite then const_write(node)
          when Hir::ArrayLit then array_literal(node)
          when Hir::LiteralSend then literal_send(node)
          when Hir::KwSplatElement then kernel("zr_ary_kw_element", expr(node.pairs))
          when Hir::HashLit then hash_literal(node)
          when Hir::RangeLit
            return static_range(node) if node.static

            staged([node.low, node.high]) do |argv|
              ends = [@f.fetch("i64", argv), @f.fetch("i64", argv, 8), imm(node.exclusive ? 1 : 0)]
              # newrange's line: a `<=>` of the ends may fail there.
              at_node(node) if @l.node_id(node) != 0
              checked(kernel("zr_range_new", *ends))
            end
          when Hir::Interp then interp(node)
          when Hir::Embedded then embedded(node)
          when Hir::RegexpLit then regexp_literal(node)
          when Hir::IvarRead then ivar_read(node)
          when Hir::FrozenString
            if node.shared == :debug && !@l.internal? then debug_literal(node, string_literal(node.value, "zr_str_new"), "zr_str_debug_frozen", site_word)
            elsif node.shared == :uminus then shared_literal(node.value, "zr_str_literal_uminus", gate: "GATE_STR_UMINUS")
            elsif node.shared then shared_literal(node.value)
            else shared_literal(node.value, "zr_str_literal_freeze", gate: "GATE_FREEZE")
            end
          when Hir::GvarRead then gvar_read(node)
          when Hir::BackRef then back_ref(node)
          when Hir::GvarWrite then gvar_write(node, expr(node.value))
          when Hir::CvarRead then cvar_read(node)
          when Hir::CvarWrite then cvar_write(node)
          when Hir::ConstOrWrite then const_or_write(node)
          when Hir::RegexpOnce then regexp_once(node)
          when Hir::Alias then alias_method(node)
          when Hir::AliasValue then alias_value(node)
          when Hir::UndefValue then undef_values(node)
          when Hir::GvarAlias then alias_global(node)
          when Hir::Undef then undef_methods(node)
          when Hir::Defined then defined(node)
          when Hir::Case then case_when(node)
          when Hir::IndexOpAssign then index_op_assign(node)
          when Hir::AttrOpAssign then attr_op_assign(node)
          when Hir::Slot then @f.fetch("i64", @rec, value_offset(node.index))
          when Hir::IvarWrite then ivar_write(node, expr(node.value))
          when Hir::IvarRun then ivar_run(node)
          when Hir::If then branch(node)
          when Hir::While then loop_while(node)
          when Hir::And, Hir::Or then logical(node)
          when Hir::Not then negate(node)
          when Hir::Begin then protect(node)
          when Hir::Retry then retry_region(node)
          when Hir::Redo then redo_body(node)
          when Hir::RedoPoint then redo_point
          else @l.unsupported(node)
          end
        end

        # The one shared frozen String of a literal. `gate` is for a literal
        # with a `.freeze` or a `-`: once the program redefines that method,
        # each run calls `fn`, which sends it.
        #: (String text, ?String fn, ?gate: String?) -> String
        def shared_literal(text, fn = "zr_str_literal_cell", gate: nil)
          kept_literal(gate: gate) do |cell|
            made = kernel(fn, cell, @f.symbol_value(@f.symbol(@l.literal(text))), imm(text.bytesize), imm(ENCODING_INDEX.fetch(text.encoding)))
            gate ? checked(made) : made
          end
        end

        # A Range literal of Integer and nil literals.
        #: (Hir::RangeLit node) -> String
        def static_range(node)
          kept_literal do |cell|
            staged([node.low, node.high]) do |argv|
              checked(kernel("zr_range_literal", cell, @f.fetch("i64", argv), @f.fetch("i64", argv, 8), imm(node.exclusive ? 1 : 0)))
            end
          end
        end

        # A Regexp literal without `#{}`, which the core compiles.
        #: (Hir::RegexpLit node) -> String
        def regexp_literal(node)
          pinned = node.pinned
          encoding = pinned ? ENCODING_INDEX.fetch(pinned) : -1
          kept_literal do |cell|
            source = @f.symbol_value(@f.symbol(@l.literal(node.source)))
            checked(kernel("zr_regexp_literal", cell, source, imm(node.source.bytesize), imm(node.options), imm(encoding)))
          end
        end

        # The one object of a literal. The block's code makes it in the site's
        # first run, keeps it alive, and puts it into the site's own word,
        # whose address the block gets. Later runs read the word, with no call.
        #: (?gate: String?) { (String) -> String } -> String
        def kept_literal(gate: nil)
          cell = @f.symbol_value(@f.symbol(@l.cache_cell("lit", 8)))
          return yield(cell) if one_time?

          hit = @f.label
          miss = @f.label
          merge, (result,) = @f.block(["i64"]) #: [String, [String]]
          word = @f.fetch("i64", cell)
          ready = @f.icmp("ne", word, imm(0))
          @f.brif(gate ? @f.band(ready, gate_clear(gate)) : ready, hit, miss)
          switch(hit)
          @f.jump(merge, [word])
          switch(miss)
          @f.jump(merge, [yield(cell)])
          switch(merge)
          result
        end

        # Runs the body only the first time the site runs, and returns nil
        # each time. The site has a flag word, set before the body runs.
        #: (Hir::Once node) -> String
        def once(node)
          cell = @f.symbol_value(@f.symbol(@l.cache_cell("once", 8)))
          run = @f.label
          skip = @f.label
          merge, (result,) = @f.block(["i64"]) #: [String, [String]]
          @f.brif(@f.icmp("eq", @f.fetch("i64", cell), imm(0)), run, skip)
          switch(skip)
          @f.jump(merge, [@qnil])
          switch(run)
          @f.store(imm(1), cell)
          expr(node.body)
          @f.jump(merge, [@qnil]) unless @f.terminated?
          switch(merge)
          result
        end

        # `-> { }`: a Proc with the lambda flag. Its `break` and `return`
        # stay inside it, so it has no call site to return to.
        #: (Hir::Lambda node) -> String
        def lambda_literal(node)
          _, block = make_block(node.block)
          kernel("zr_proc_lambda", block)
        end

        # `[a, b]`: a new Array of the values, from a table or from record
        # slots (`Literals`). A splat pushes its elements. A frozen literal
        # (a shareable constant's) gets the flag with no send, as compile.c
        # freezes what it built.
        #: (Hir::ArrayLit node) -> String
        def array_literal(node)
          elements = node.elements
          parts = Literals.array_parts(elements) if elements.none?(Hir::Splat)
          ary = if parts.nil? then kept { |slot| gather(elements, slot, node) }
                elsif parts.empty? then kernel("zr_ary_new", imm(0))
                elsif parts.size == 1
                  part_values(elements) do |words, text|
                    text ? kernel("zr_ary_of_literals", imm(elements.size), words, text) : kernel("zr_ary_of", imm(elements.size), words)
                  end
                else
                  kept do |slot|
                    made = -> { @f.fetch("i64", @rec, value_offset(slot)) }
                    @f.store(kernel("zr_ary_new", imm(elements.size)), @rec, value_offset(slot))
                    parts.each do |part|
                      part_values(part) do |words, text|
                        text ? kernel("zr_ary_push_literals", made.call, imm(part.size), words, text) : kernel("zr_ary_push_words", made.call, words, imm(part.size))
                      end
                    end
                    made.call
                  end
                end
          node.frozen ? kernel("zr_literal_freeze", ary) : ary
        end

        # `{k => v, **h}`: a new Hash of the pairs, as an Array literal has
        # its values. A `**value` merges in before the part after it runs.
        # Only a call whose keywords are one `**h` alone passes h, and not a
        # new Hash.
        #: (Hir::HashLit node) -> String
        def hash_literal(node)
          # The frame stands at the literal while a key's `hash` or a
          # `**value`'s to_hash runs, as newhash's node is.
          here = -> { at_node(node) unless @l.internal? }
          pairs = node.pairs
          first = pairs.first
          if pairs.size == 2 && first.is_a?(Hir::HashSplat) && (call = @lent&.[](node))
            value = expr(first.value)
            # A call's lone `**value` (`Sends#keyword_args`), which the call
            # itself converts.
            at_node(call) unless @l.internal?
            return checked(kernel("zr_kw_lend", value))
          end

          parts = Literals.hash_parts(pairs)
          hash = if parts.empty? then kernel("zr_hash_new")
                 elsif parts.size == 1 && !first.is_a?(Hir::HashSplat)
                   hash_of(pairs, here)
                 else
                   kept do |slot|
                     at = value_offset(slot)
                     made = -> { @f.fetch("i64", @rec, at) }
                     @f.store(kernel("zr_hash_new"), @rec, at)
                     parts.each { |part| @f.store(checked(hash_part(part, made, here)), @rec, at) }
                     made.call
                   end
                 end
          node.frozen ? kernel("zr_literal_freeze", hash) : hash
        end

        # The Hash of `pairs`, which are not many and have no `**value`. If
        # the literal keys are all different, no run looks one up.
        #: (Array[Hir::node?] pairs, ^() -> void here) -> String
        def hash_of(pairs, here)
          return hash_of_table(pairs) if Literals.table?(pairs)

          names = Literals.names(pairs)
          return hash_of_names(pairs, names, here) if names

          keys = Literals.keys(pairs) unless one_time?
          return hash_of_keys(pairs, keys, here) if keys

          staged(pairs) do |argv|
            here.call
            checked(kernel("zr_hash_of", imm(pairs.size / 2), argv))
          end
        end

        # The Hash of pairs that are all in the binary. If each value is the
        # same object each time, the site keeps the Hash, and gives copies.
        #: (Array[Hir::node?] pairs) -> String
        def hash_of_table(pairs)
          kept = !one_time? && pairs.each_slice(2).all? { |_, value| Literals.fixed?(value) }
          part_values(pairs) do |words, text|
            rest = [imm(pairs.size / 2), words, text || imm(0)]
            checked(kept ? kernel("zr_hash_of_kept", literal_cell, *rest) : kernel("zr_hash_of_literals", *rest))
          end
        end

        # The Hash of pairs whose keys are the Symbols `names`, as a call
        # passes its keywords.
        #: (Array[Hir::node?] pairs, Array[Symbol] names, ^() -> void here) -> String
        def hash_of_names(pairs, names, here)
          staged(pairs.each_slice(2).map(&:last)) do |argv|
            here.call
            kernel("zr_hash_of_keywords", @f.symbol_value(@f.symbol(@l.keyword_table([names.size, *names]))), argv)
          end
        end

        # The Hash of pairs with the literals `keys`, whose codes the site
        # keeps.
        #: (Array[Hir::node?] pairs, Array[Hir::node?] keys, ^() -> void here) -> String
        def hash_of_keys(pairs, keys, here)
          staged(pairs.each_slice(2).map(&:last)) do |argv|
            here.call
            part_values(keys) { |words, text| kernel("zr_hash_of_keys", literal_cell, imm(keys.size), words, text || imm(0), argv) }
          end
        end

        # The address of a new word for the object that a literal keeps.
        #: () -> String
        def literal_cell = @f.symbol_value(@f.symbol(@l.cache_cell("lit", 8)))

        # Puts one part of a literal in the Hash that `made` reads.
        #: (Array[Hir::node?] part, ^() -> String made, ^() -> void here) -> String
        def hash_part(part, made, here)
          first = part.first
          if first.is_a?(Hir::HashSplat)
            value = expr(first.value)
            here.call
            return kernel("zr_hash_update", made.call, value)
          end

          part_values(part) do |words, text|
            here.call
            count = imm(part.size / 2)
            text ? kernel("zr_hash_store_literals", made.call, count, words, text) : kernel("zr_hash_store_pairs", made.call, count, words)
          end
        end

        # Gives the block a record slot for the object that it makes, until
        # it returns the object.
        #: () { (Integer) -> String } -> String
        def kept
          slot = reserve(1)
          made = yield slot
          release(slot)
          made
        end

        # Gives the block the address of the values of `part`: a table, or
        # the slots that it runs them into. For a table with Strings it also
        # gives the address of their bytes.
        #: (Array[Hir::node?] part) { (String, String?) -> String } -> String
        def part_values(part)
          return staged(part) { |argv| yield argv, nil } unless Literals.table?(part)

          words, text = @l.literal_table(part.map { |n| table_word(n) })
          yield @f.symbol_value(@f.symbol(words)), text && @f.symbol_value(@f.symbol(text))
        end

        # The word of a literal in a table, or for a String its bytes and the
        # word without their place.
        #: (Hir::node? node) -> (Integer | Symbol | [String, Integer])
        def table_word(node)
          literal = node #: Hir::Literal | Hir::FrozenString
          case (v = literal.value)
          when Integer then (v << 1) | 1
          when Float then flonum_word(v)
          when nil then @l.const("QNIL")
          when true then @l.const("QTRUE")
          when false then @l.const("QFALSE")
          when Symbol then v
          else
            text = v #: String
            word = @l.const("LITERAL_TEXT") | (ENCODING_INDEX.fetch(text.encoding) << @l.const("LITERAL_ENCODING_SHIFT")) |
                   (text.bytesize << @l.const("LITERAL_BYTES_SHIFT"))
            if literal.is_a?(Hir::Literal)
              word |= @l.const("LITERAL_NEW") | ((@l.const(coderange(text)) / @l.const("FL_CR_7BIT")) << @l.const("LITERAL_CODERANGE_SHIFT"))
              word |= @l.const("LITERAL_CHILLED") if literal.chilled && !@l.internal?
            end
            [text.b, word]
          end #: Integer | Symbol | [String, Integer]
        end

        # A statement whose value is not used. A range literal there makes
        # no Range, as compile.c drops newrange when it is `popped`: only its
        # ends run. An Array literal with no splat likewise makes no Array,
        # and a Hash literal no Hash: no key answers its `hash`, and a
        # `**value` is not converted. A parenthesized one is a Seq, all of it
        # unused. The value of a block that runs inline is not popped: the
        # iterator drops it.
        #: (Hir::node node, ?popped: bool) -> String
        def unused(node, popped: true)
          case node
          when Hir::Seq then seq(node) { |last| unused(last, popped: popped) }
          when Hir::If
            after = @f.label
            each_way(node) do |way|
              unused(way, popped: popped) if way
              @f.jump(after) unless @f.terminated?
            end
            switch(after)
            @qnil
          when Hir::RangeLit
            return expr(node) unless popped

            [node.low, node.high].each { |part| expr(part) unless @f.terminated? }
            @qnil
          when Hir::ArrayLit
            return expr(node) if !popped || Scope.spread?(node.elements)

            node.elements.each { |part| unused(part) unless @f.terminated? }
            @qnil
          when Hir::HashLit
            return expr(node) unless popped

            node.pairs.compact.each { |part| unused(part.is_a?(Hir::HashSplat) ? part.value : part) unless @f.terminated? }
            @qnil
          when Hir::Literal then popped ? @qnil : expr(node)
          when Hir::Assign
            slot = double_slot(node) or return assign(node)

            write_number(slot, number(node.value, shared: true))
            @qnil
          else expr(node)
          end
        end

        #: (Hir::Assign node) -> String
        def assign(node)
          slot = double_slot(node)
          return write_local(slot_at(node), node.depth, expr(node.value), node.name) unless slot

          write_number(slot, number(node.value, shared: true))
          slot_value(slot)
        end

        # The statements of `node`. The block lowers the last one.
        #: (Hir::Seq node) { (Hir::node) -> String } -> String
        def seq(node)
          last = nil #: String?
          node.stmts.each_with_index do |s, i|
            last = i == node.stmts.size - 1 ? yield(s) : unused(s)
            break if @f.terminated?
          end
          last || @qnil
        end

        #: (Hir::Literal node) -> String
        def literal(node)
          v = node.value
          case v
          when Integer
            if v.bit_length < 63
              imm((v << 1) | 1)
            else
              text = v.to_s
              kept_literal { |cell| kernel("zr_big_literal", cell, @f.symbol_value(@f.symbol(@l.literal(text))), imm(text.bytesize)) }
            end
          when Float then float_literal(v)
          when Symbol then symbol(v)
          when String
            s = string_literal(v, node.chilled && !@l.internal? ? "zr_str_new_chilled" : "zr_str_new")
            node.chilled == :debug && !@l.internal? ? debug_literal(node, s, "zr_str_created") : s
          when nil then @qnil
          when true then imm(@l.const("QTRUE"))
          when false then imm(@l.const("QFALSE"))
          end #: String
        end

        # A Float literal that fits a flonum is its rotated bits, computed
        # at compile time, exactly as zr_float_new makes it. +0.0 is the
        # flonum zero.
        # Any other double is a heap cell, which its site makes once.
        #: (Float v) -> String
        def float_literal(v)
          word = flonum_word(v)
          return imm(word) if word

          bits = [v].pack("E").unpack1("q<") #: Integer
          kept_literal { |cell| kernel("zr_float_literal", cell, imm(bits)) }
        end

        # The flonum word of `v` as a signed 64-bit value, or nil if the
        # double does not fit.
        #: (Float v) -> Integer?
        def flonum_word(v)
          return nil unless Literals.flonum?(v)

          b = [v].pack("E").unpack1("Q<") #: Integer
          word = b.zero? ? @l.const("FLONUM_ZERO") : (((b << 3) | (b >> 61)) & 0xFFFF_FFFF_FFFF_FFFE) | 2
          [word].pack("Q<").unpack1("q<") #: Integer
        end

        # `"a#{b}c"`: the kernel joins the parts to a new String
        # (lib/zr/runtime/kernel/interpolation.rb). The literal parts are in
        # a table, and each other part has a record slot.
        #: (Hir::Interp node) -> String
        def interp(node)
          words, text = @l.literal_table(node.parts.map { |part| Literals.text?(part) ? table_word(part) : 0 })
          values = node.parts.reject { |part| Literals.text?(part) }
          # The kernel can make the text of the last value itself, because no
          # part runs after it. But a frame shows the line of a `#{}` while a
          # `to_s` runs, and the line of the string while the parts join.
          last = values.last
          last = nil unless last.is_a?(Hir::Embedded) && last.using.nil? && last.line == node.line
          text_of = lambda do |part|
            literal = part.value if part.is_a?(Hir::Literal)
            next shared_literal(literal) if literal.is_a?(String)

            expr(last && part.equal?(last) ? last.value : part)
          end
          staged(values, evaluate: text_of) do |argv|
            here = last || node
            at_node(here) if @l.node_id(here) != 0
            bytes = text ? @f.symbol_value(@f.symbol(text)) : imm(0)
            checked(kernel("zr_str_interp", imm(node.parts.size), @f.symbol_value(@f.symbol(words)), bytes, imm(values.size), argv))
          end
        end

        # `#{value}`: the text of the value. A String is its own, and any
        # other value goes to the kernel (zr_interp_text).
        #: (Hir::Embedded node) -> String
        def embedded(node)
          return refined_text(node) if node.using

          v = expr(node.value)
          made = lambda do
            at_node(node) if @l.node_id(node) != 0
            checked(kernel("zr_interp_text", v))
          end
          return made.call if one_time?

          cell = @f.label
          kept = @f.label
          other = @f.label
          merge, (result,) = @f.block(["i64"]) #: [String, [String]]
          @f.brif(cellp(v), cell, other)
          switch(cell)
          type = @f.band(header(v), imm(@l.const("T_MASK")))
          @f.brif(@f.icmp("eq", type, imm(@l.const("T_STRING"))), kept, other)
          switch(kept)
          @f.jump(merge, [v])
          switch(other)
          @f.jump(merge, [made.call])
          switch(merge)
          result
        end

        # The same under refinements: a value that is not its own text gets
        # `to_s` as a send, which looks for a refined one.
        #: (Hir::Embedded node) -> String
        def refined_text(node)
          slot = reserve(1)
          at = value_offset(slot)
          @f.store(expr(node.value), @rec, at)
          kept = @f.label
          sent = @f.label
          merge, (result,) = @f.block(["i64"]) #: [String, [String]]
          v = @f.fetch("i64", @rec, at)
          @f.brif(kernel("zr_interp_plain_p", v), kept, sent)
          switch(kept)
          @f.jump(merge, [v])
          switch(sent)
          said = call(any_receiver(@l.noted(Scope.text_send(node, slot), node)))
          @f.jump(merge, [kernel("zr_obj_as_string_result", said, @f.fetch("i64", @rec, at))])
          switch(merge)
          release(slot)
          result
        end

        # A C extension's require: it runs the extension's Init function,
        # which the binary finds in the bundle that it loads with dlopen, or
        # which the link relinked into the binary with the bundle's
        # initializers (`Ext::Source#mode`).
        #: (Hir::ExtInit node) -> String
        def ext_init(node)
          if node.mode == :dynamic
            checked(kernel("zr_ext_load", shared_literal(node.library.to_s), shared_literal(node.init)))
          else
            names = %w[zr_ext_ zr_ext_inits_ zr_ext_inits_end_ zr_ext_offsets_ zr_ext_offsets_end_ zr_ext_base_]
            checked(kernel("zr_ext_embedded", *names.map { |prefix| symbol_address("#{prefix}#{node.init}") }))
          end
        end

        # The address of the global `name`, which another unit or the link
        # defines.
        #: (String name) -> String
        def symbol_address(name) = @f.symbol_value(@f.symbol(name, colocated: false))

        # A String literal, built by `fn` and tagged with the file's script
        # encoding. UTF-8 is the usual encoding and needs no number. A new
        # String gets the coderange that CRuby's compiler scans its literal
        # for; a shared one gets it as it is interned.
        #: (String text, String fn) -> String
        def string_literal(text, fn)
          bytes = @f.symbol_value(@f.symbol(@l.literal(text)))
          index = ENCODING_INDEX.fetch(text.encoding)
          s = if index == ENCODING_INDEX.fetch(::Encoding::UTF_8) then kernel(fn, bytes, imm(text.bytesize))
              else kernel("#{fn}_at", bytes, imm(text.bytesize), imm(index))
              end
          return s unless NEW_STRINGS.include?(fn)

          kernel("zr_str_set_coderange", s, imm(@l.const(coderange(text))))
          s
        end

        # The kernel functions that make a new String of a literal's bytes.
        NEW_STRINGS = %w[zr_str_new zr_str_new_chilled].freeze #: Array[String]

        # The name of the coderange that a scan of `text` keeps.
        #: (String text) -> String
        def coderange(text)
          if text.ascii_only? && text.encoding.ascii_compatible? then "FL_CR_7BIT"
          elsif text.valid_encoding? then "FL_CR_VALID"
          else "FL_CR_BROKEN"
          end
        end

        # A String literal under --debug=frozen-string-literal: the kernel
        # function `fn` gives it the file and line of `node`.
        #: (Hir::Literal | Hir::FrozenString node, String s, String fn, *String site) -> String
        def debug_literal(node, s, fn, *site)
          file = @f.symbol_value(@f.symbol(@l.file_bytes))
          kernel(fn, *site, s, file, imm(@l.shown_file.bytesize), imm(node.line))
        end

        # ruby's own index for an encoding. A String contains this index
        # at run time.
        ENCODING_INDEX = ::Encoding.list.each_with_index.to_h.freeze #: Hash[Encoding, Integer]

        # The special globals: `$!` is in the task, `$~` and `$_` are in
        # the frame, and `$<` is ARGF. All others (`$.` too) are in the
        # globals table, where the core sets them.
        #: (Hir::GvarRead node) -> String
        def gvar_read(node)
          return kernel("zr_gvar_errinfo") if node.name == :$!
          return kernel("zr_backref_get") if node.name == :$~
          return kernel("zr_lastline_get") if node.name == :$_

          # `$<` is the real ARGF, even if a program redefines ARGF.
          return kernel("zr_core_class", sym_word(:ARGF)) if node.name == :$<
          # `$=` does nothing any more: a read warns and gives false.
          if node.name == :$= && !@l.internal?
            at_node(node)
            return checked(kernel("zr_gvar_ignorecase"))
          end

          # Outside the main ractor, a program's global read raises unless
          # CRuby keeps that global per ractor. The core reads without this
          # check.
          return kernel("zr_gvar_get", sym_word(node.name)) if @l.internal?

          # The read may warn (an unset global under $VERBOSE) at its line.
          at_node(node)
          checked(kernel("zr_gvar_read", sym_word(node.name)))
        end

        # The globals that ruby hooks: a write checks the value, or raises
        # for a read-only name. The core library writes them unchecked.
        HOOKED_GVARS = Set.new(%i[
          $! $@ $& $` $' $+ $$ $? $* $< $FILENAME $LOAD_PATH $LOADED_FEATURES $-a $-l $-p $-W
          $; $, $/ $\\ $stdout $stderr $0 $VERBOSE $. $= $-i
        ]).freeze #: Set[Symbol]

        # `$~` and `$_` are in the frame. The others are globals, and a
        # trace_var command on one runs at this line.
        #: (Hir::GvarWrite node, String v) -> String
        def gvar_write(node, v)
          name = node.name
          return kernel("zr_backref_set", v) if name == :$~ && @l.internal?
          return kernel("zr_lastline_set", v) if name == :$_

          at_node(node)
          return checked(kernel("zr_backref_assign", v)) if name == :$~

          return checked(kernel("zr_gvar_store", sym_word(name), v)) if @l.internal?

          checked(kernel("zr_ractor_gvar_check", sym_word(name)))
          return checked(kernel("zr_gvar_assign", sym_word(name), v)) unless HOOKED_GVARS.include?(name)

          checked(kernel("zr_gvar_hooked", sym_word(node.shown || name), sym_word(name), v))
        end

        # `$1`, `$&`, `` $` ``, `$'` and `$+`: the groups of `$~`, or nil
        # with no match.
        #: (Hir::BackRef node) -> String
        def back_ref(node)
          at_node(node)
          case node.kind
          when :nth then checked(kernel("zr_backref_nth", imm(node.number.to_i)))
          when :last, :pre, :post then checked(kernel("zr_backref_#{node.kind}"))
          else raise ArgumentError, "#{node.kind} is not a back reference"
          end
        end

        #: (Hir::CvarRead node) -> String
        def cvar_read(node)
          at_node(node)
          checked(kernel("zr_cvar_get", @cref, sym_word(node.name)))
        end

        #: (Hir::Undef node) -> String
        def undef_methods(node)
          at_node(node)
          node.names.each { |name| checked(kernel("zr_undef", definee, sym_word(name))) }
          @qnil
        end

        #: (Hir::Alias node) -> String
        def alias_method(node)
          at_node(node)
          checked(kernel("zr_alias", definee, sym_word(node.new_name), sym_word(node.old_name)))
        end

        # The cref's class, for `alias` and `undef`, or the raise when it
        # can have no methods.
        #: () -> String
        def definee = checked(kernel("zr_cref_definee", @cref))

        # `/#{x}/o` runs its site once. The regexp stays in the literal
        # table, and every later run reads it from there. A thread that
        # reaches the site while another makes it waits, which can raise.
        #: (Hir::RegexpOnce node) -> String
        def regexp_once(node)
          index = site_word
          cached = checked(kernel("zr_regexp_once", index))
          make = @f.label
          have = @f.label
          merge, (result,) = @f.block(["i64"]) #: [String, [String]]
          @f.brif(@f.icmp("eq", cached, @qnil), make, have)
          switch(have)
          @f.jump(merge, [cached])
          switch(make)
          made = expr(node.value)
          kept = kernel("zr_regexp_once_set", index, made)
          @f.jump(merge, [kept]) unless @f.terminated?
          switch(merge)
          result
        end

        # The names stay in record slots, because making one can start a
        # collection.
        #: (Hir::AliasValue node) -> String
        def alias_value(node)
          staged([node.new_name, node.old_name]) do |slots, _base|
            at_node(node)
            checked(kernel("zr_alias_value", definee, @f.fetch("i64", slots), @f.fetch("i64", slots, 8)))
          end
        end

        #: (Hir::UndefValue node) -> String
        def undef_values(node)
          staged(node.names) do |slots, _base|
            node.names.each_index do |i|
              at_node(node)
              checked(kernel("zr_undef_value", cref_class, @f.fetch("i64", slots, 8 * i)))
            end
          end
          @qnil
        end

        #: (Hir::GvarAlias node) -> String
        def alias_global(node)
          at_node(node)
          checked(kernel("zr_gvar_alias", sym_word(node.new_name), sym_word(node.old_name)))
          @qnil
        end

        #: (Hir::CvarWrite node) -> String
        def cvar_write(node)
          v = expr(node.value)
          at_node(node)
          refinement_self_check
          checked(kernel("zr_cvar_set", @cref, sym_word(node.name), v))
        end

        # `Name ||= value`: the constant if it is set and truthy, else the
        # assignment.
        #: (Hir::ConstOrWrite node) -> String
        def const_or_write(node)
          at_node(node)
          current = if node.scope.nil?
                      kernel("zr_const_lookup", @cref, sym_word(node.name))
                    else
                      kernel("zr_const_lookup_at", scope_class(node.scope), sym_word(node.name))
                    end
          have = @f.label
          set = @f.label
          merge, (result,) = @f.block(["i64"]) #: [String, [String]]
          @f.brif(@f.band(@f.icmp("ne", current, qundef), truthy(current)), have, set)
          switch(have)
          @f.jump(merge, [current])
          switch(set)
          v = expr(node.value)
          refinement_self_check
          checked(kernel("zr_const_set", scope_class(node.scope), sym_word(node.name), v))
          @f.jump(merge, [v])
          switch(merge)
          result
        end

        #: (Symbol name) -> String
        def symbol(name)
          sym_value(name)
        end
      end
    end
  end
end
