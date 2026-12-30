# frozen_string_literal: true

# `Sends` that read or change the elements of an Array or the bytes of a
# String in place, with no call.

module Zr
  class Lower
    class Function
      # @rbs module-self: Function
      module Sends

        # The calls of OPT_ENTRIES that a site does itself, and the class
        # that it does them for. `<<` has a second common class, String,
        # whose append is the kernel's.
        IN_PLACE = {
          :[] => "G_ARRAY", :[]= => "G_ARRAY", :<< => "G_ARRAY", push: "G_ARRAY", pop: "G_ARRAY", shift: "G_ARRAY", empty?: "G_ARRAY",
          getbyte: "G_STRING", setbyte: "G_STRING"
        }.freeze #: Hash[Symbol, String]

        private

        # The class of IN_PLACE for this call, or nil. An element is read
        # or written in place by one plain index only.
        #: (Hir::Send node) -> String?
        def in_place_class(node)
          return if %i[[] []=].include?(node.name) && !plain_index?(node)

          IN_PLACE[node.name]
        end

        #: (Hir::Send node) -> bool
        def plain_index?(node)
          plain = node.kwargs.nil? && node.block.nil? && node.args.none?(Hir::Splat)
          plain && node.args.size == (node.name == :[] ? 1 : 2)
        end

        # The call on a receiver of its class (`in_place_class`), while the
        # method is the core's (its gate is clear). The value goes to
        # `site.done`. A case that needs more than a few loads and stores,
        # or that raises, goes to `slow`, the kernel's entry.
        #: (CallSite site, String slow) -> void
        def element(site, slow)
          case site.node.name
          when :[], :[]= then array_element(site, slow)
          when :<< then array_append(site, "GATE_LTLT", slow)
          when :push then array_append(site, "GATE_PUSH", slow)
          when :pop, :shift then array_take(site, slow)
          when :empty? then array_empty(site, slow)
          else string_byte(site, slow)
          end
        end

        # `a[i]` and `a[i] = v` at a fixnum index in range. A negative
        # index and one past the end are the kernel's.
        #: (CallSite site, String slow) -> void
        def array_element(site, slow)
          read = site.node.name == :[]
          index = @f.fetch("i64", site.argv)
          i = @f.sshr(index, imm(1))
          ok = @f.band(@f.icmp("ne", @f.band(index, imm(1)), imm(0)), @f.icmp("ult", i, array_len(site.recv)))
          ok = @f.band(ok, gate_clear(read ? "GATE_AREF" : "GATE_ASET"))
          flags = nil #: String?
          unless read
            flags = header(site.recv)
            ok = @f.band(ok, thawed(flags))
          end
          proceed(ok, slow)
          at = element_address(array_ptr(site.recv), i)
          if read
            @f.jump(site.done, [@f.fetch("i64", at, region: :malloc)])
          else
            value = @f.fetch("i64", site.argv, 8)
            @f.store(value, at, region: :malloc)
            cell_barrier(site.recv, value, flags)
            @f.jump(site.done, [value])
          end
        end

        # `h[k]` and `h[k] = v` on a Hash. The kernel's functions take the
        # operands in registers.
        #: (CallSite site, String other) -> void
        def hash_element(site, other)
          read = site.node.name == :[]
          proceed(gate_clear(read ? "GATE_HASH_AREF" : "GATE_HASH_ASET"), other)
          key = @f.fetch("i64", site.argv)
          found = read ? kernel("zr_hash_get", site.recv, key) : kernel("zr_hash_set", site.recv, key, @f.fetch("i64", site.argv, 8))
          @f.jump(site.done, [checked(found)])
        end

        # `a << v` and `a.push(v)` on an Array with room for the value.
        #: (CallSite site, String gate, String slow) -> void
        def array_append(site, gate, slow)
          ary = site.recv
          value = @f.fetch("i64", site.argv)
          flags = header(ary)
          len = array_len(ary)
          room = @f.icmp("slt", len, @f.fetch("i64", ary, off(@l.layout("RArray"), "capa"), region: :heap))
          proceed(@f.band(@f.band(room, thawed(flags)), gate_clear(gate)), slow)
          @f.store(value, element_address(array_ptr(ary), len), region: :malloc)
          resize(ary, @f.iadd(len, imm(1)))
          cell_barrier(ary, value, flags)
          @f.jump(site.done, [ary])
        end

        # `a.pop` and `a.shift` on an Array that is not empty. A shift moves
        # no elements: the Array starts one later, as zr_ary_drop_front has it.
        #: (CallSite site, String slow) -> void
        def array_take(site, slow)
          ary = site.recv
          last = site.node.name == :pop
          len = array_len(ary)
          full = @f.icmp("ne", len, imm(0))
          proceed(@f.band(@f.band(full, thawed(header(ary))), gate_clear(last ? "GATE_POP" : "GATE_SHIFT")), slow)
          left = @f.isub(len, imm(1))
          ptr = array_ptr(ary)
          value = @f.fetch("i64", last ? element_address(ptr, left) : ptr, region: :malloc)
          unless last
            array = @l.layout("RArray")
            capa = @f.fetch("i64", ary, off(array, "capa"), region: :heap)
            @f.store(@f.iadd(ptr, imm(8)), ary, off(array, "ptr"), region: :heap)
            @f.store(@f.isub(capa, imm(1)), ary, off(array, "capa"), region: :heap)
          end
          resize(ary, left)
          @f.jump(site.done, [value])
        end

        # `a.empty?` on an Array.
        #: (CallSite site, String slow) -> void
        def array_empty(site, slow)
          proceed(gate_clear("GATE_EMPTY_P"), slow)
          @f.jump(site.done, [@f.csel(@f.icmp("eq", array_len(site.recv), imm(0)), imm(@l.const("QTRUE")), imm(@l.const("QFALSE")))])
        end

        # `s.getbyte(i)` and `s.setbyte(i, b)` on a String at a fixnum
        # index in range, with a fixnum byte, as zr_str_byte_at and
        # zr_str_setbyte do them. A write also needs a String that may
        # change and has its bytes for itself, and clears what the String
        # remembers of a scan of them (zr_str_modified). Without this,
        # `bm_ruby_xor` spends three fifths of its time in the entries.
        #: (CallSite site, String slow) -> void
        def string_byte(site, slow)
          string = @l.layout("RString")
          str = site.recv
          index = @f.fetch("i64", site.argv)
          i = @f.sshr(index, imm(1))
          ok = @f.band(@f.icmp("ne", @f.band(index, imm(1)), imm(0)), @f.icmp("ult", i, @f.fetch("i64", str, off(string, "len"), region: :heap)))
          if site.node.name == :getbyte
            proceed(@f.band(ok, gate_clear("GATE_GETBYTE")), slow)
            byte = @f.uextend("i64", @f.fetch("i8", @f.iadd(@f.fetch("i64", str, off(string, "ptr"), region: :heap), i), region: :malloc))
            @f.jump(site.done, [@f.bor(@f.ishl(byte, imm(1)), imm(1))])
          else
            byte = @f.fetch("i64", site.argv, 8)
            flags = header(str)
            sealed = @l.const("FL_FREEZE") | @l.const("FL_CHILLED") | @l.const("FL_LOCKED") | @l.const("FL_SHARED")
            ok = @f.band(ok, @f.icmp("ne", @f.band(byte, imm(1)), imm(0)))
            ok = @f.band(ok, @f.icmp("eq", @f.band(flags, imm(sealed)), imm(0)))
            proceed(@f.band(ok, gate_clear("GATE_SETBYTE")), slow)
            at = @f.iadd(@f.fetch("i64", str, off(string, "ptr"), region: :heap), i)
            @f.store(@f.ireduce("i8", @f.sshr(byte, imm(1))), at, region: :malloc)
            @f.store(@f.band(flags, imm(@l.const("FL_CR_CLEAR"))), str, off(@l.layout("RBasic"), "flags"), region: :heap)
            @f.jump(site.done, [byte])
          end
        end

        # Goes on when `ok`, and to `slow` when not.
        #: (String ok, String slow) -> void
        def proceed(ok, slow)
          go = @f.label
          @f.brif(ok, go, slow)
          switch(go)
        end

        # Whether a cell with the header `flags` is not frozen.
        #: (String flags) -> String
        def thawed(flags) = @f.icmp("eq", @f.band(flags, imm(@l.const("FL_FREEZE"))), imm(0))

        #: (String ptr, String i) -> String
        def element_address(ptr, i) = @f.iadd(ptr, @f.ishl(i, imm(3)))

        #: (String ary, String len) -> void
        def resize(ary, len) = @f.store(len, ary, off(@l.layout("RArray"), "len"), region: :heap)

        #: (String ary) -> String
        def array_ptr(ary) = @f.fetch("i64", ary, off(@l.layout("RArray"), "ptr"), region: :heap)

        #: (String ary) -> String
        def array_len(ary) = @f.fetch("i64", ary, off(@l.layout("RArray"), "len"), region: :heap)
      end
    end
  end
end
