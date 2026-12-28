# frozen_string_literal: true

require_relative "grid"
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
        # @rbs @short: ^(Integer) -> bool
        # @rbs @symbols: bool
        # @rbs @frequency: IR::Frequency
        # @rbs @uses: Hash[String, Integer]
        # @rbs @tracks: Hash[String, Track]
        # @rbs @reads: Array[untyped]
        # @rbs @block_of: Hash[String, String]
        # @rbs @again: Hash[String, IR::Inst]
        # @rbs @const: Hash[String, true]
        # @rbs @last: Hash[String, IR::Inst]
        # @rbs @starts: Hash[String, Integer]
        # @rbs @ends: Hash[String, Integer]
        # @rbs @regions: Integer
        # @rbs @lifts: Hash[String, Array[String]]
        # @rbs @added: Hash[String, Array[Site]]
        # @rbs @addresses: Hash[String, IR::Inst]
        # @rbs @types: Hash[String, String?]?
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
        end

        # A new place where a value is in a register: in `block`, just before
        # the instruction `before` or, when it is nil, before the terminator.
        # `inst` makes it, and `uses` are the instructions that read it.
        # `word` is the offset of a word of the record that holds the value
        # there, or nil.
        # @rbs skip -- in sig/zr/backend/native/split.rbs
        Site = Struct.new(:block, :before, :uses, :word, :inst)

        # The instructions that give the same address each time.
        ADDRESSES = %i[symbol_value stack_addr func_addr].freeze #: Array[IR::op]
        # The longest chain of instructions that this pass makes again.
        DEPTH = 3
        # The region of a value that each region makes for itself.
        NONE = -1

        # `short` tells whether one instruction makes a constant. `symbols`
        # is whether the address of a symbol is worth a register: if not, the
        # backend makes it at each read.
        # @rbs f: IR::Function
        # @rbs pools: Pools
        # @rbs frequency: IR::Frequency
        # @rbs short: ^(Integer) -> bool
        # @rbs symbols: bool
        # @rbs return: IR::Function
        def self.run(f, pools, frequency, short:, symbols: true) = new(f, pools, frequency, short, symbols).run

        #: (IR::Function f, Pools pools, IR::Frequency frequency, ^(Integer) -> bool short, bool symbols) -> void
        def initialize(f, pools, frequency, short, symbols)
          @f = f
          @pools = pools
          @frequency = frequency
          @short = short
          @symbols = symbols
          @tracks = {}
        end

        #: () -> IR::Function
        def run
          return @f if @f.analysis.rpo.size != @f.blocks.size

          number_regions
          survey
          return @f if @reads.empty?

          follow
          place
          keep.each { |t| @tracks.delete(t.name) }
          rewrite unless @tracks.empty?
          @f
        end

        private

        # Gives a number to the region at the start and at the end of each
        # block, and finds the blocks before the loops with no call.
        #: () -> void
        def number_regions
          idom = @f.analysis.idom
          quiet = {} #: Hash[String, bool]
          open = {} #: Hash[String, bool]
          @last = {}
          @f.blocks.each do |b|
            at = b.insts.rindex { |i| i.op == :call || i.op == :call_indirect }
            @last[b.name] = b.insts[at] if at && !@frequency.cold?(b.name)
          end
          still = {} #: Hash[String, bool]
          @f.analysis.loops.each { |l| still[l.header] = l.body.none? { |name| @last.key?(name) } }
          @starts = {}
          @ends = {}
          count = 0
          @f.analysis.rpo.each do |b|
            name = b.name
            open[name] = open?(name, idom, quiet, still)
            quiet[name] = open.fetch(name) && !@last.key?(name)
            up = idom[name]
            @starts[name] = open.fetch(name) && up ? @ends.fetch(up) : (count += 1)
            @ends[name] = @last.key?(name) ? (count += 1) : @starts.fetch(name)
          end
          @regions = count
          lift(idom, still, open)
        end

        # For each block, the blocks before the loops with no call that
        # contain it, the innermost loop first.
        #: (Hash[String, String?] idom, Hash[String, bool] still, Hash[String, bool] open) -> void
        def lift(idom, still, open)
          @lifts = {}
          return if still.none? { |_, quiet| quiet }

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

        # Finds the reads that need a place (`@reads`: the value, the block,
        # the instruction, its index and the region): a read in another
        # region than the one of the definition, which is a read after a
        # call, and each read of a value that a region makes for itself.
        #: () -> void
        def survey
          @uses = @f.analysis.uses
          @block_of = {}
          @again = {}
          @const = {}
          @reads = []
          region_of = {} #: Hash[untyped, Integer]
          @f.analysis.rpo.each do |b|
            name = b.name
            region = @starts.fetch(name)
            last = @last[name]
            b.params.each do |v, _|
              region_of[v] = region
              @block_of[v] = name
            end
            at = 0
            b.insts.each do |i|
              i.args.each { |a| (from = region_of[a]) && from != region && @reads.push(a, name, i, at, region) }
              i.targets&.each { |_, args| args.each { |a| (from = region_of[a]) && from != region && @reads.push(a, name, i, at, region) } }
              if last && (i.op == :call || i.op == :call_indirect)
                # The last call of the block opens the region of its end.
                region = i.equal?(last) ? @ends.fetch(name) : (@regions += 1)
              end
              i.results.each do |v|
                from = region_after(i, v, region) or next
                region_of[v] = from
                @block_of[v] = name
              end
              at += 1
            end
          end
        end

        # The region of the result `v` of `i`, or nil when the backend makes
        # it at each read: a short constant, and the address of a slot. With
        # one read, it makes a constant or an address there too.
        #: (IR::Inst i, String v, Integer region) -> Integer?
        def region_after(i, v, region)
          case i.op
          when :iconst
            @const[v] = true
            @again[v] = i
            return NONE if i.type == "f64"

            NONE if i.type == "i64" && @uses.fetch(v, 0) > 1 && !@short.call(i.args[0])
          when :symbol_value
            @again[v] = i
            NONE if @symbols && @uses.fetch(v, 0) > 1
          when :stack_addr
            @again[v] = i
            nil
          when :iadd, :func_addr
            @again[v] = i
            region
          when :load
            @again[v] = i if i.region == :fixed
            region
          else region
          end
        end

        # Makes the tracks of the values of these reads.
        #: () -> void
        def follow
          loaded = [] #: Array[String]
          k = 0
          while k < @reads.size
            v = @reads[k]
            unless @tracks.key?(v)
              made = @again[v]
              made = nil unless made && again?(made, DEPTH)
              track(v, made)
              loaded << v unless made
            end
            k += 5
          end
          @homes = Homes.of(@f, loaded)
        end

        #: (String v, IR::Inst? made) -> Track
        def track(v, made) = @tracks[v] = Track.new(v, @block_of[v] || @f.entry_block.name, made)

        # Whether `i` gives the same value at each place, and costs no more
        # than a load: a constant, the address of a symbol, a slot or a
        # function, one plus a constant, or a load of a word that does not
        # change.
        #: (IR::Inst i, Integer depth) -> bool
        def again?(i, depth)
          return true if i.op == :iconst || ADDRESSES.include?(i.op)
          return false if depth.zero?

          a, b = i.args
          if i.op == :iadd
            a, b = b, a if @const.key?(a)
            return false unless @const.key?(b)
          end
          from = @again[a]
          from && from.op != :iconst ? again?(from, depth - 1) : false
        end

        # Gives each of these reads its place. They come in dominator order,
        # so a place that a read can use is there before the read.
        #: () -> void
        def place
          @added = {}
          homes = @homes
          block = nil #: String?
          events = nil #: Array[untyped]?
          marks = e = k = 0
          while k < @reads.size
            v, name, i, at, region = @reads[k, 5]
            k += 5
            if homes
              unless name.equal?(block)
                block = name
                events = homes.events(name)
                marks = homes.start(name)
                e = 0
              end
              while events && (event = events[e]) && event[4] < at
                marks = homes.step(marks, event)
                e += 1
              end
            end
            find(@tracks.fetch(v), name, i, region, marks).uses << i
          end
        end

        # The place of `t` for a read in `region`, at the instruction `at` of
        # `block`: one that dominates it, or a new one.
        # @rbs t: Track
        # @rbs block: String
        # @rbs at: IR::Inst?
        # @rbs region: Integer
        # @rbs marks: Integer
        # @rbs return: Site
        def find(t, block, at, region, marks)
          sites = t.sites[region] ||= []
          site = sites.find { |s| s.block == block || @f.analysis.dominates?(s.block, block) }
          sites << (site = make(t, block, at, region, marks)) unless site
          site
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
            i.args.each { |a| (o = @tracks[a] || again(a)) && find(o, block, at, region, marks).uses << i if IR.value?(a) }
            site.inst = i
          else
            site.word = @homes&.word(t.name, marks)
          end
          t.cost += @frequency.of(block)
          (@added[block] ||= []) << site
          site
        end

        # What a new instruction starts from is made there too, but for what
        # the backend makes at each read.
        #: (String a) -> Track?
        def again(a)
          i = @again.fetch(a)
          return if i.op == :stack_addr || (i.op == :symbol_value && !@symbols) || (i.op == :iconst && @short.call(i.args[0]))

          track(a, i)
        end

        # Selects the values that keep a callee-saved register for all of
        # their life: the ones whose loads cost the most, as long as a
        # register is free where they live. The values that share a register
        # must be worth its save and restore together. A value that is worth
        # nearly nothing does not count.
        #: () -> Array[Track]
        def keep
          loaded = @tracks.each_value.reject(&:made)
          loaded.each { |t| t.cost += @frequency.of(t.home) if t.sites.any? { |_, sites| sites.any? { |s| s.word.nil? } } }
          loaded.select! { |t| t.cost * 8 >= @pools.open_cost }
          return loaded.clear if loaded.sum(&:cost) <= @pools.open_cost

          live = pieces(loaded)
          mates = partners(live)
          grid = Grid.new(@f)
          taken = Array.new(@pools.callee.size) { grid.words } #: Array[Array[Integer]]
          members = Array.new(@pools.callee.size) { [] } #: Array[Array[Track]]
          at = {} #: Hash[String, Integer]
          loaded.sort_by.with_index { |t, n| [-t.cost, n] }.each do |t|
            cells = grid.cells(live.fetch(t.name))
            first = mates[t.name]&.filter_map { |m| at[m] }&.first
            r = first if first && Grid.free?(taken.fetch(first), cells)
            r ||= taken.index { |words| Grid.free?(words, cells) } or next
            Grid.take(taken.fetch(r), cells)
            members.fetch(r) << t
            at[t.name] = r
          end
          members.select { |ts| ts.sum(&:cost) > @pools.open_cost }.flatten
        end

        # Where each of these values is live (`Ranges#pieces`), from the reads
        # that need a place. A read in the region of the definition is not
        # among them. So this is an estimate, which is enough to select.
        #: (Array[Track] loaded) -> Hash[String, Array[Integer]]
        def pieces(loaded)
          walk = Ranges::Walk.new(@f)
          reads = loaded.to_h { |t| [t.name, [[], []]] } #: Hash[String, [Array[Integer], Array[Integer]]]
          k = 0
          while k < @reads.size
            if (blocks, points = reads[@reads[k]])
              b = walk.order.fetch(@reads[k + 1])
              point = (2 * @reads[k + 3]) + 1
              if blocks.last == b
                points[-1] = point
              else
                blocks << b
                points << point
              end
            end
            k += 5
          end
          loaded.to_h do |t|
            blocks, points = reads.fetch(t.name)
            home = @f.blocks.fetch(walk.order.fetch(t.home))
            at = home.insts.index { |i| i.results.include?(t.name) }
            [t.name, walk.pieces(walk.order.fetch(t.home), at ? (2 * at) + 2 : 0, blocks, points)]
          end
        end

        # For each value, the values that a jump passes to it or that it is
        # passed to: with one register for both, the jump moves nothing.
        #: (Hash[String, untyped] names) -> Hash[String, Array[String]]
        def partners(names)
          params = {} #: Hash[String, Array[[String, String]]]
          @f.blocks.each { |b| params[b.name] = b.params unless b.params.empty? }
          mates = {} #: Hash[String, Array[String]]
          @f.blocks.each do |b|
            b.insts.last&.targets&.each do |to, args|
              args.each_with_index do |a, k|
                next unless names.key?(a) && names.key?(v = params.fetch(to)[k][0])

                (mates[a] ||= []) << v
                (mates[v] ||= []) << a
              end
            end
          end
          mates
        end

        # Adds the loads and the instructions of the places, and a store for
        # each value that no word of the record holds at one of them. Then
        # each read uses the value of its place. What nothing reads any more
        # goes. The counts of the reads stay right (`Analysis#uses`).
        #: () -> void
        def rewrite
          stored = {} #: Hash[String, IR::Inst]
          @addresses = {}
          names = {} #: Hash[Site, String]
                  .compare_by_identity
          @tracks.each_value do |t|
            t.sites.each_value do |sites|
              sites.each do |s|
                names[s] = name = @f.value
                s.inst ||= load_of(t, s, stored)
                s.inst.results = [name]
                s.inst.args.each { |a| read_more(a, 1) if IR.value?(a) }
              end
            end
          end
          stored.each_value { |i| i.args.each { |a| read_more(a, 1) } }
          @tracks.each_value do |t|
            t.sites.each_value { |sites| sites.each { |s| s.uses.each { |i| rename(i, t.name, names.fetch(s)) } } }
          end
          insert(names, stored)
          IR::Passes::DCE.run(@f)
        end

        # The load of `t` at the place `s`: from a word of the record that
        # holds it there, or from a slot of its own, which `stored` fills.
        #: (Track t, Site s, Hash[String, IR::Inst] stored) -> IR::Inst
        def load_of(t, s, stored)
          if s.word
            homes = @homes #: Homes
            return IR::Inst.new(:load, type: "i64", args: [address(homes.slot)], offset: s.word, flags: "notrap aligned", region: :slot)
          end

          types = @types ||= IR::Types.of(@f)
          store = stored[t.name] ||= IR::Inst.new(:store, args: [t.name, address(@f.slot(8))], flags: "notrap aligned", region: :slot)
          IR::Inst.new(:load, type: types.fetch(t.name), args: [store.args[1]], flags: "notrap aligned", region: :slot)
        end

        # The address of a slot, which `insert` makes at the start of the
        # function. The passes can have dropped the one that the lowering made.
        #: (String slot) -> String
        def address(slot)
          (@addresses[slot] ||= IR::Inst.new(:stack_addr, type: "i64", args: [slot], results: [@f.value])).results[0]
        end

        #: (String v, Integer count) -> void
        def read_more(v, count) = @uses[v] = @uses.fetch(v, 0) + count

        # An instruction that reads `from` two times comes here two times.
        #: (IR::Inst i, String from, String to) -> void
        def rename(i, from, to)
          count = replace(i.args, from, to)
          i.targets&.each_with_index do |(name, args), k|
            next unless args.include?(from)

            # Two jumps can share the pair, so this makes a new one.
            args = args.dup
            count += replace(args, from, to)
            i.targets[k] = [name, args]
          end
          return if count.zero?

          read_more(to, count)
          left = @uses.fetch(from) - count
          left.zero? ? @uses.delete(from) : @uses[from] = left
        end

        # Returns how many it replaced.
        #: (Array[untyped] args, String from, String to) -> Integer
        def replace(args, from, to)
          count = 0
          args.each_with_index do |a, k|
            next unless a == from

            args[k] = to
            count += 1
          end
          count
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
      end
    end
  end
end
