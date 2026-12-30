# frozen_string_literal: true

# `Sends` that read or write one pair of a Hash by a literal key.

module Zr
  class Lower
    class Function
      module Sends
        # @type instance: Function

        private

        # Whether `node` is `h[:name]`, `h["name"]` or a write of such an
        # element, whose site finds the pair itself (`keyed`).
        #: (Hir::Send node) -> bool
        def keyed?(node)
          return false unless node.opt && %i[[] []=].include?(node.name) && plain_index?(node)

          literal_key?(node.args.first) && !one_time? && !owner_using?(node) && !traced?
        end

        #: (Hir::node? key) -> bool
        def literal_key?(key)
          return key.shared == true if key.is_a?(Hir::FrozenString)

          key.is_a?(Hir::Literal) && (key.value.is_a?(Symbol) || (key.value.is_a?(String) && key.chilled != :debug))
        end

        # `recv[key]` and `recv[key] = value`. The Hashes that one place of a
        # program works on mostly have their pairs in the same order. So the
        # site keeps the number of the entry that had the key the last time
        # (KeySite, lib/zr/runtime/kernel/hash.rb), and looks there first.
        # When another key has that place, the kernel looks for this one.
        #
        # A String literal makes no String here. Only the send does, which
        # is for a receiver that can see it: one that is no plain Hash, that
        # compares by identity, or that calls its default proc. After such a
        # read, the write of `h["name"] ||= v` sends that String too, since
        # the default proc may have changed it.
        #: (Hir::Send node) -> String
        def keyed(node)
          read = node.name == :[]
          key = node.args.first
          text = Literals.value(key).is_a?(String)
          base = reserve(node.args.size + 1)
          @f.store(expr(node.recv), @rec, value_offset(base))
          @f.store(expr(node.args.last), @rec, value_offset(base + 2)) unless read
          at_node(node)
          recv = @f.fetch("i64", @rec, value_offset(base))
          value = read ? nil : @f.fetch("i64", @rec, value_offset(base + 2))
          site = key_site(key, text)

          heap = @f.label
          plain = @f.label
          slow = @f.aside(@f.label)
          other = @f.aside(@f.label)
          done, (result,) = @f.block(["i64"]) #: [String, [String]]
          @f.brif(cellp(recv), heap, other)
          switch(heap)
          hash = @f.icmp("eq", class_word(recv), global("G_HASH"))
          @f.brif(@f.band(hash, gate_clear(read ? "GATE_HASH_AREF" : "GATE_HASH_ASET")), plain, other)
          switch(plain)
          made = @key_slots&.[](key) if value
          proceed(@f.icmp("eq", @f.fetch("i64", @rec, value_offset(made)), @qnil), other) if made
          @f.jump(done, [keyed_entry(recv, key, site, value, slow)])
          switch(slow)
          @f.jump(done, [checked(keyed_search(recv, key, site, value, other))])
          switch(other)
          @f.store(key_object(key), @rec, value_offset(base + 1))
          argv = @f.iadd(@rec, imm(value_offset(base + 1)))
          sent = cached_send(node, recv, imm(node.args.size), argv, @qnil)
          @f.jump(done, [node.write && value ? value : sent])
          switch(done)
          release(base)
          result
        end

        # Reads the entry that the site keeps the number of, or writes `value`
        # to it. Goes to `slow` when it has another key.
        #: (String recv, Hir::node? key, String site, String? value, String slow) -> String
        def keyed_entry(recv, key, site, value, slow)
          hash = @l.layout("RHash")
          entry = @l.layout("HEntry")
          text = Literals.value(key).is_a?(String)
          number = @f.fetch("i64", site, region: :sites)
          ok = @f.icmp("ult", number, @f.uextend("i64", @f.fetch("i32", recv, off(hash, "len"), region: :heap)))
          # No String literal but a frozen one is the same object each time.
          barred = (value ? @l.const("FL_FREEZE") : 0) | (text && key.is_a?(Hir::Literal) ? @l.const("FL_IDENTITY") : 0)
          unless barred.zero?
            flags = header(recv)
            ok = @f.band(ok, @f.icmp("eq", @f.band(flags, imm(barred)), imm(0)))
          end
          proceed(ok, slow)
          at = @f.iadd(@f.fetch("i64", recv, off(hash, "entries"), region: :heap), @f.imul(number, imm(entry.size)))
          word = text ? @f.fetch("i64", site, off(@l.layout("KeySite"), "text"), region: :sites) : key_object(key)
          proceed(@f.icmp("eq", @f.fetch("i64", at, off(entry, "key"), region: :malloc), word), slow)
          return @f.fetch("i64", at, off(entry, "value"), region: :malloc) unless value

          @f.store(value, at, off(entry, "value"), region: :malloc)
          cell_barrier(recv, value, flags)
          value
        end

        # The kernel's search for the key. Goes to `other` when the literal's
        # String must be made for it.
        #: (String recv, Hir::node? key, String site, String? value, String other) -> String
        def keyed_search(recv, key, site, value, other)
          text = Literals.value(key)
          if text.is_a?(Symbol)
            return kernel("zr_hash_aset_sym", recv, key_object(key), value, site) if value

            return kernel("zr_hash_aref_sym", recv, key_object(key), site)
          end

          literal = [@f.symbol_value(@f.symbol(@l.literal(text))), imm(text.bytesize), imm(Expressions::ENCODING_INDEX.fetch(text.encoding))]
          found = value ? kernel("zr_hash_aset_text", recv, value, site, *literal) : kernel("zr_hash_aref_text", recv, site, *literal)
          settled = @f.label
          @f.brif(@f.icmp("eq", found, imm(@l.const("NO_ANSWER"))), other, settled)
          switch(settled)
          found
        end

        # The site's KeySite. The two sends of `h[:name] += 1` have the same
        # node for the key, and one KeySite.
        #: (Hir::node? key, bool text) -> String
        def key_site(key, text)
          fresh = {} #: Hash[Hir::node?, String]
          sites = @key_sites ||= fresh.compare_by_identity
          @f.symbol_value(@f.symbol(sites[key] ||= @l.cache_cell("key", text ? @l.layout("KeySite").size : 8)))
        end

        # The key as a send passes it. `h["name"] += 1` makes one String for
        # its two sends: the slot has it, or nil before the first.
        #: (Hir::node? key) -> String
        def key_object(key)
          slot = @key_slots&.[](key)
          return expr(key) unless slot

          fresh = @f.label
          kept = @f.label
          done, (result,) = @f.block(["i64"]) #: [String, [String]]
          made = @f.fetch("i64", @rec, value_offset(slot))
          @f.brif(@f.icmp("eq", made, @qnil), fresh, kept)
          switch(kept)
          @f.jump(done, [made])
          switch(fresh)
          made = expr(key)
          @f.store(made, @rec, value_offset(slot))
          @f.jump(done, [made])
          switch(done)
          result
        end
      end
    end
  end
end
