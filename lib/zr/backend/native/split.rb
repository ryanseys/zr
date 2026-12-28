# frozen_string_literal: true

require_relative "homes"
require_relative "ranges"
require_relative "../../ir/passes/dce"
require_relative "../../ir/types"

module Zr
  module Backend
    module Native
      # Prepares a function for `Regalloc`: a value that lives across a call
      # gets a callee-saved register only when that is worth its cost. Any
      # other value is split at the calls. Each part between two calls that
      # reads the value loads it one time, and that load is a value of its
      # own, which can use any register.
      #
      # A callee-saved register costs a save and a restore at each run of
      # the function, and there are few of them. A value in the record
      # (`Homes`) costs one load for each part. So a method with no loop
      # usually takes no callee-saved register, and a loop keeps in registers
      # the values that it reads in each round.
      #
      # The unit of the split is a region: the blocks and parts of blocks
      # that no call separates. A call on a slow path (`IR::Frequency`) does
      # not end a region, because `Regalloc` saves the registers around it.
      # A read uses the load of its region that dominates it, or makes one.
      # A read in a loop with no call puts the load before the loop.
      #
      # The addresses and the wide constants that the lowering makes in the
      # entry block are made again in each region that reads them, in the
      # same way: they need no store and no load.
      class Split
        # @rbs @f: IR::Function
        # @rbs @pools: Pools
        # @rbs @near: ^(Integer, Integer) -> bool
        # @rbs @short: ^(Integer) -> bool
        # @rbs @frequency: IR::Frequency
        # @rbs @tracks: Hash[String, Track]
        # @rbs @calls: Hash[String, Integer]
        # @rbs @starts: Hash[String, Integer]
        # @rbs @ends: Hash[String, Integer]
        # @rbs @lifts: Hash[String, Array[String]]
        # @rbs @homes: Homes?

        # One value that this pass follows. `home` is the block that defines
        # it. `made` is the instruction that makes it again, or nil for a
        # value that is loaded. `sites` are its places by region, and `cost`
        # is the estimated number of runs of the loads that it needs.
        class Track
          attr_reader :name #: String
          attr_reader :home #: String
          attr_reader :made #: IR::Inst?
          attr_reader :sites #: Hash[Integer, Array[Site]]
          attr_accessor :cost #: Float

          #: (String name, String home, IR::Inst? made) -> void
          def initialize(name, home, made)
            @name = name
            @home = home
            @made = made
            @sites = {}
            @cost = 0.0
          end

          # The places that this pass adds.
          #: () -> Array[Site]
          def added = @sites.each_value.flat_map { |all| all.select(&:uses) }
        end

        # A place where a value is in a register: the definition (`uses` is
        # nil), or a new one, in `block` just before the instruction `before`
        # or, when it is nil, before the terminator. `inst` makes it, and
        # `uses` are the instructions that read it. `word` is the offset of a
        # word of the record that holds the value there, or nil.
        # @rbs skip -- in sig/zr/backend/native/split.rbs
        Site = Struct.new(:block, :before, :uses, :word, :inst)

        # The operand of a load and of a store that is its address.
        ADDRESS_AT = { load: 0, store: 1 }.freeze #: Hash[IR::op, Integer]
        # The instructions that give the same address each time.
        ADDRESSES = %i[symbol_value stack_addr func_addr].freeze #: Array[IR::op]
        # The longest chain of instructions that this pass makes again.
        DEPTH = 3

        # `near` tells whether one load or store encodes an offset for a
        # width, and `short` whether one instruction makes a constant.
        # `symbols` is whether the address of a symbol is worth a register:
        # if not, the backend makes it at each read.
        # @rbs f: IR::Function
        # @rbs pools: Pools
        # @rbs frequency: IR::Frequency
        # @rbs near: ^(Integer, Integer) -> bool
        # @rbs short: ^(Integer) -> bool
        # @rbs symbols: bool
        # @rbs return: IR::Function
        def self.run(f, pools, frequency, near:, short:, symbols: true) = new(f, pools, frequency, near, short, symbols).run

        # @rbs f: IR::Function
        # @rbs pools: Pools
        # @rbs frequency: IR::Frequency
        # @rbs near: ^(Integer, Integer) -> bool
        # @rbs short: ^(Integer) -> bool
        # @rbs symbols: bool
        # @rbs return: void
        def initialize(f, pools, frequency, near, short, symbols)
          @f = f
          @pools = pools
          @frequency = frequency
          @near = near
          @short = short
          @symbols = symbols
          @tracks = {}
        end

        #: () -> IR::Function
        def run
          return @f if @f.analysis.rpo.size != @f.blocks.size

          survey
          fold_addresses
          follow_made
          loaded = follow_loaded
          return @f if @tracks.empty?

          @homes = Homes.of(@f, loaded.map(&:name))
          number_regions
          place
          kept = keep(loaded)
          kept.each { |t| @tracks.delete(t.name) }
          rewrite
          prune
          IR::Passes::DCE.run(@f)
        end

        private

        # Finds the calls, the definitions and the number of reads of each
        # value, and the constants and the addresses.
        #: () -> void
        def survey
          @def_of = {} #: Hash[String, IR::Inst]
          @block_of = {} #: Hash[String, String]
          @const = {} #: Hash[String, Integer]
          @reads = Hash.new(0) #: Hash[String, Integer]
          @sums = [] #: Array[IR::Inst]
          @calling = {} #: Hash[String, bool]
          @f.blocks.each do |b|
            b.params.each { |v, _| @block_of[v] = b.name }
            b.insts.each do |i|
              case i.op
              when :iconst then @const[i.results[0]] = i.args[0]
              when :iadd then @sums << i
              when :call, :call_indirect then @calling[b.name] = true
              end
              i.args.each { |a| @reads[a] += 1 if IR.value?(a) }
              i.targets&.each { |_, args| args.each { |a| @reads[a] += 1 } }
              i.results.each do |v|
                @def_of[v] = i
                @block_of[v] = b.name
              end
            end
          end
        end

        # A load or store through a base plus a constant takes the base and
        # adds the constant to its own offset, when nothing else reads the
        # sum and the instruction encodes the offset. The sum is then dead,
        # and the base is what the next steps follow.
        #: () -> void
        def fold_addresses
          return if @sums.empty?

          sums = {} #: Hash[String, [String, Integer]]
          @sums.each do |i|
            a, b = i.args
            a, b = b, a if @const.key?(a)
            next if @const.key?(a) || !@const.key?(b) || i.type == "i32" || i.type == "i8"

            k = @const.fetch(b)
            sums[i.results[0]] = [a, k >= 1 << 63 ? k - (1 << 64) : k]
          end
          return if sums.empty?

          accesses = {} #: Hash[String, Array[[IR::Inst, Integer]]]
          @f.blocks.each do |b|
            b.insts.each do |i|
              at = ADDRESS_AT[i.op] or next
              (accesses[i.args[at]] ||= []) << [i, at] if sums.key?(i.args[at])
            end
          end
          # The last sum of a chain goes first, because it can free its base.
          sums.reverse_each do |v, (base, k)|
            through = accesses[v] or next
            next if through.size != @reads[v]
            next unless through.all? { |i, _| @near.call(i.offset + k, IR::Types::WIDTH.fetch(i.type || "i64")) }

            through.each do |i, at|
              i.args[at] = base
              i.offset += k
              (accesses[base] ||= []) << [i, at] if sums.key?(base)
            end
            @reads[base] += through.size - 1
            @reads[v] = 0
          end
          @f.changed!(:insts)
        end

        # The values to make again in each region: a constant that takes
        # more than one instruction and an address, when more than one
        # instruction reads it. With one read, the backend makes it there.
        #: () -> void
        def follow_made
          @def_of.each do |v, i|
            next if i.op != :iconst && (i.op != :symbol_value || !@symbols)
            next if @reads[v] < 2 && i.type != "f64"
            next if i.op == :iconst && i.type != "f64" && (i.type != "i64" || @short.call(i.args[0]))

            follow(v, i)
          end
        end

        #: (String v, IR::Inst? made) -> Track
        def follow(v, made) = @tracks[v] = Track.new(v, @block_of.fetch(v), made)

        # The values that are live across a call, but for the ones above.
        # An address that is a sum is also made again.
        #: () -> Array[Track]
        def follow_loaded
          return [] if @calling.none? { |name, _| !@frequency.cold?(name) }

          skip = @def_of.filter_map { |v, i| v if i.op == :iconst || i.op == :symbol_value || i.op == :stack_addr }.to_set
          @ranges = Ranges.new(@f, @frequency, skip: skip)
          loaded = [] #: Array[Track]
          @ranges.names.each_with_index do |v, n|
            next unless @ranges.hot[n]

            made = @def_of[v]
            made = nil unless made && again?(made, DEPTH)
            t = follow(v, made)
            loaded << t unless made
          end
          loaded
        end

        # Whether `i` gives the same value at each place, and costs no more
        # than a load: the address of a symbol, a slot or a function, one
        # plus a constant, or a load of a word that does not change.
        #: (IR::Inst i, Integer depth) -> bool
        def again?(i, depth)
          return true if ADDRESSES.include?(i.op)
          return false if depth.zero?

          case i.op
          when :iadd
            a, b = i.args
            a, b = b, a if @const.key?(a)
            return false unless @const.key?(b)
          when :load
            return false unless i.region == :fixed

            a = i.args[0]
          else return false
          end
          from = @def_of[a]
          from ? again?(from, depth - 1) : false
        end

        # Gives a number to the region at the start and at the end of each
        # block, and finds the blocks before the loops with no call.
        #: () -> void
        def number_regions
          idom = @f.analysis.idom
          quiet = {} #: Hash[String, bool]
          open = {} #: Hash[String, bool]
          calls = @calling.reject { |name, _| @frequency.cold?(name) }
          still = {} #: Hash[String, bool]
          @f.analysis.loops.each { |l| still[l.header] = l.body.none? { |name| calls.key?(name) } }
          @starts = {}
          @ends = {}
          count = 0
          @f.analysis.rpo.each do |b|
            name = b.name
            open[name] = open?(name, idom, quiet, still)
            quiet[name] = open.fetch(name) && !calls.key?(name)
            up = idom[name]
            @starts[name] = open.fetch(name) && up ? @ends.fetch(up) : (count += 1)
            @ends[name] = calls.key?(name) ? (count += 1) : @starts.fetch(name)
          end
          @regions = count
          @lifts = {}
          @f.blocks.each do |b|
            into = [] #: Array[String]
            l = @frequency.loop_of(b.name)
            while l && still.fetch(l.header) && open.fetch(l.header)
              into << (up = idom.fetch(l.header)) #: String
              l = @frequency.loop_of(up)
            end
            @lifts[b.name] = into unless into.empty?
          end
        end

        # Whether no call can run between the end of the immediate dominator
        # of `name` and the start of `name`.
        # @rbs name: String
        # @rbs idom: Hash[String, String?]
        # @rbs quiet: Hash[String, bool]
        # @rbs still: Hash[String, bool]
        # @rbs return: bool
        def open?(name, idom, quiet, still)
          stop = idom[name] or return false
          return false if still.key?(name) && !still.fetch(name)

          analysis = @f.analysis
          analysis.preds.fetch(name).all? do |p|
            # A back edge of a loop with no call.
            next true if still.key?(name) && analysis.dominates?(name, p)

            p = idom[p] while p != stop && quiet[p]
            p == stop
          end
        end

        # Walks the blocks in dominator order, and gives each read of a
        # value that this pass follows its place.
        #: () -> void
        def place
          @added = {} #: Hash[String, Array[Site]]
          homes = @homes
          @f.analysis.rpo.each do |b|
            name = b.name
            region = @starts.fetch(name)
            cold = @frequency.cold?(name)
            marks = homes ? homes.start(name) : 0
            events = homes&.events(name)
            e = 0
            last = last_call(b) unless cold
            b.params.each { |v, _| (t = @tracks[v]) && t.sites[region] = [Site.new(name)] }
            b.insts.each do |i|
              i.args.each { |a| (t = @tracks[a]) && use(t, name, i, i, region, marks) }
              i.targets&.each { |_, args| args.each { |a| (t = @tracks[a]) && use(t, name, i, i, region, marks) } }
              if homes && events && e < events.size && events[e][1].equal?(i)
                marks = homes.step(marks, events[e])
                e += 1
              end
              if last && (i.op == :call || i.op == :call_indirect)
                # The last call of the block opens the region of its end.
                region = i.equal?(last) ? @ends.fetch(name) : (@regions += 1)
              end
              i.results.each do |v|
                t = @tracks[v]
                t.sites[region] = [Site.new(name)] if t && t.made.nil?
              end
            end
          end
        end

        #: (IR::Block b) -> IR::Inst?
        def last_call(b)
          b.insts.reverse_each { |i| return i if i.op == :call || i.op == :call_indirect }
          nil
        end

        # The instruction `reader` reads `t` in `region`, at the instruction
        # `at` of `block`.
        # @rbs t: Track
        # @rbs block: String
        # @rbs at: IR::Inst?
        # @rbs reader: IR::Inst
        # @rbs region: Integer
        # @rbs marks: Integer
        # @rbs return: void
        def use(t, block, at, reader, region, marks)
          sites = t.sites[region] ||= []
          site = sites.find { |s| s.block == block || @f.analysis.dominates?(s.block, block) }
          unless site
            site = make(t, block, at, region, marks)
            sites << site
          end
          site.uses << reader if site.uses
        end

        # A new place for `t`, just before `at`, or before the loops with no
        # call that contain it.
        # @rbs t: Track
        # @rbs block: String
        # @rbs at: IR::Inst?
        # @rbs region: Integer
        # @rbs marks: Integer
        # @rbs return: Site
        def make(t, block, at, region, marks)
          @lifts[block]&.each do |before|
            break unless @f.analysis.dominates?(t.home, before) && @ends.fetch(before) == region
            break if @frequency.of(before) > @frequency.of(block)

            block = before
            at = nil
            marks = @homes ? @homes.leave(before) : 0
          end
          site = Site.new(block, at, [])
          if (made = t.made)
            i = IR::Inst.new(made.op, type: made.type, args: made.args.dup, offset: made.offset, flags: made.flags, region: made.region)
            i.args.each { |a| (o = @tracks[a] || again(a)) && use(o, block, at, i, region, marks) }
            site.inst = i
          else
            site.word = @homes&.word(t.name, marks)
          end
          t.cost += @frequency.of(block)
          (@added[block] ||= []) << site
          site
        end

        # What a new instruction starts from is made there too.
        #: (untyped a) -> Track?
        def again(a)
          i = @def_of[a]
          return if i.nil? || i.op == :iconst || (i.op == :symbol_value && !@symbols)

          follow(a, i) if again?(i, DEPTH)
        end

        # Selects the values that keep a callee-saved register for all of
        # their life: the ones whose loads cost the most, as long as a
        # register is free where they live. The values that share a register
        # must be worth its save and restore together.
        #: (Array[Track] loaded) -> Array[Track]
        def keep(loaded)
          return [] if loaded.empty?

          loaded.each { |t| t.cost += @frequency.of(t.home) if t.added.any? { |s| s.word.nil? } }
          mates = partners(loaded)
          taken = Array.new(@pools.callee.size) { [] } #: Array[Array[Integer?]]
          members = Array.new(@pools.callee.size) { [] } #: Array[Array[Track]]
          at = {} #: Hash[String, Integer]
          loaded.sort_by.with_index { |t, n| [-t.cost, n] }.each do |t|
            pieces = @ranges.pieces.fetch(@ranges.numbers.fetch(t.name))
            first = mates[t.name]&.filter_map { |m| at[m] }&.first
            r = first if first && free?(taken.fetch(first), pieces)
            r ||= taken.index { |blocks| free?(blocks, pieces) } or next
            take(taken.fetch(r), pieces)
            members.fetch(r) << t
            at[t.name] = r
          end
          members.select { |ts| ts.sum(&:cost) > @pools.open_cost }.flatten
        end

        # For each value, the values that a jump passes to it or that it is
        # passed to: with one register for both, the jump moves nothing.
        #: (Array[Track] loaded) -> Hash[String, Array[String]]
        def partners(loaded)
          names = loaded.to_h { |t| [t.name, true] }
          params = @f.blocks.to_h { |b| [b.name, b.params] }
          mates = {} #: Hash[String, Array[String]]
          @f.blocks.each do |b|
            b.insts.last&.targets&.each do |to, args|
              args.each_with_index do |a, k|
                v = params.fetch(to)[k][0]
                next unless names.key?(a) && names.key?(v)

                (mates[a] ||= []) << v
                (mates[v] ||= []) << a
              end
            end
          end
          mates
        end

        # Whether no value of `blocks` is live where `pieces` are.
        #: (Array[Integer?] blocks, Array[Integer] pieces) -> bool
        def free?(blocks, pieces)
          k = 0
          while k < pieces.size
            mask = blocks[pieces[k]]
            return false if mask && mask.anybits?(((2 << (pieces[k + 2] - pieces[k + 1])) - 1) << pieces[k + 1])

            k += 3
          end
          true
        end

        #: (Array[Integer?] blocks, Array[Integer] pieces) -> void
        def take(blocks, pieces)
          pieces.each_slice(3) do |b, from, to|
            blocks[b] = (blocks[b] || 0) | (((2 << (to - from)) - 1) << from)
          end
        end

        # Adds the loads and the instructions of the places, and a store for
        # each value that no word of the record holds at one of them. Then
        # each read uses the value of its place.
        #: () -> void
        def rewrite
          stored = {} #: Hash[String, IR::Inst]
          @addresses = {} #: Hash[String, IR::Inst]
          names = {} #: Hash[Site, String]
                  .compare_by_identity
          @tracks.each_value do |t|
            t.added.each do |s|
              names[s] = name = @f.value
              s.inst ||= load_of(t, s, stored)
              s.inst.results = [name]
            end
          end
          @tracks.each_value do |t|
            t.added.each { |s| s.uses.each { |i| rename(i, t.name, names.fetch(s)) } }
          end
          insert(names, stored)
          @f.changed!(:insts)
        end

        # The load of `t` at the place `s`: from a word of the record that
        # holds it there, or from a slot of its own, which `stored` fills.
        #: (Track t, Site s, Hash[String, IR::Inst] stored) -> IR::Inst
        def load_of(t, s, stored)
          if s.word
            homes = @homes #: Homes
            return IR::Inst.new(:load, type: "i64", args: [address(homes.slot)], offset: s.word, flags: "notrap aligned", region: :slot)
          end

          @types ||= IR::Types.of(@f)
          store = stored[t.name] ||= IR::Inst.new(:store, args: [t.name, address(@f.slot(8))], flags: "notrap aligned", region: :slot)
          IR::Inst.new(:load, type: @types.fetch(t.name), args: [store.args[1]], flags: "notrap aligned", region: :slot)
        end

        # The address of a slot, which `insert` makes at the start of the
        # function. The passes can have dropped the one that the lowering made.
        #: (String slot) -> String
        def address(slot)
          (@addresses[slot] ||= IR::Inst.new(:stack_addr, type: "i64", args: [slot], results: [@f.value])).results[0]
        end

        #: (IR::Inst i, String from, String to) -> void
        def rename(i, from, to)
          i.args = i.args.map { |a| a == from ? to : a } if i.args.include?(from)
          i.targets&.each { |target| target[1] = target[1].map { |a| a == from ? to : a } if target[1].include?(from) }
        end

        # Puts each new instruction at its place, and each store after the
        # definition of its value.
        #: (Hash[Site, String] names, Hash[String, IR::Inst] stored) -> void
        def insert(names, stored)
          stores = stored.keys.group_by { |v| @block_of.fetch(v) }
          blocks = @f.blocks.to_h { |b| [b.name, b] }
          (@added.keys | stores.keys).each do |name|
            b = blocks.fetch(name)
            before = {} #: Hash[IR::Inst, Array[IR::Inst]]
                     .compare_by_identity
            last = b.insts.last #: IR::Inst
            @added[name]&.each { |s| (before[s.before || last] ||= []) << s.inst if names.key?(s) }
            after = (stores[name] || []).to_h { |v| [v, stored.fetch(v)] }
            insts = b.params.filter_map { |v, _| after.delete(v) }
            b.insts.each do |i|
              if (new = before[i])
                insts.concat(new)
              end
              insts << i
              i.results.each { |v| (s = after.delete(v)) && insts << s } unless after.empty?
            end
            b.insts.replace(insts)
          end
          @f.entry_block.insts.unshift(*@addresses.values)
        end

        # Drops the block parameters that nothing reads any more, with the
        # arguments that the edges pass for them.
        #: () -> void
        def prune
          into = {} #: Hash[String, Array[untyped]]
          @f.blocks.each { |b| b.insts.last&.targets&.each { |target| (into[target[0]] ||= []) << target } }
          uses = @f.analysis.uses.dup
          uses.default = 0
          place = {} #: Hash[String, IR::Block]
          work = [] #: Array[IR::Block]
          @f.blocks.each do |b|
            next if b.params.empty? || b.equal?(@f.entry_block)

            b.params.each { |v, _| place[v] = b }
            work << b
          end
          while (b = work.pop)
            dead = b.params.each_index.select { |k| uses[b.params[k][0]].zero? }
            next if dead.empty?

            dead.reverse_each do |k|
              b.params.delete_at(k)
              into[b.name]&.each do |target|
                target[1] = target[1].dup
                a = target[1].delete_at(k)
                uses[a] -= 1
                work << place[a] if uses[a].zero? && place.key?(a)
              end
            end
          end
          @f.changed!(:insts)
        end
      end
    end
  end
end
