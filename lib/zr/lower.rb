# frozen_string_literal: true

require "digest/sha2"
require_relative "hir"
require_relative "ir"
require_relative "obj/model"
require_relative "refused"
require_relative "machine/frame_words"
require_relative "lower/function"

module Zr
  # Lowers the HIR to the IR, over the zr runtime: one Function per scope
  # (the toplevel, each def, class body and block), the data that they
  # refer to, and the FrameMeta records that backtraces read.
  class Lower
    # @rbs @program: Hir::Program
    # @rbs @ids: Hash[untyped, Integer]?
    # @rbs @kernel: Machine::Description | Machine::Lower
    # @rbs @target: Target
    # @rbs @symbols: Machine::Symbols?
    # @rbs @fixed: Hash[String, Integer] | Hash[String?, Integer] | nil
    # @rbs @units: Cache::Unit?
    # @rbs @unit_keys: Array[String?]?
    # @rbs @entry: String
    # @rbs @internal: bool
    # @rbs @plain_new: bool
    # @rbs @script: Integer
    # @rbs @ext: bool
    # @rbs @unit_internal: bool?
    # @rbs @unit_hidden: bool?
    # @rbs @kind: Function::kind
    # @rbs @outer: Outer?
    # @rbs @file: String
    # @rbs @warnings: Array[String]
    # @rbs @data: Array[Obj::Datum]
    # @rbs @metas: Hash[String, Obj::Datum]
    # @rbs @nested_scopes: Array[Lower::Nested]?
    # @rbs @unit_source: String?
    # @rbs @functions: Array[IR::Function]
    # @rbs @prefix: String
    # @rbs @next: Integer
    # @rbs @lits: Integer
    # @rbs @sites: Integer
    # @rbs @pool: Array[[Obj::reloc_kind, String]]
    # @rbs @pool_at: Hash[[Obj::reloc_kind, String], Integer]
    # @rbs @spelled: Hash[untyped, Integer]
    # @rbs @file_bytes: Hash[String, String]
    # @rbs @keyword_tables: Hash[Array[Integer | String | Symbol | nil], String]
    # @rbs @unit_body: Hir::node?
    # @rbs @unit_defs: Hash[Hir::Def, bool]?
    # @rbs @inline_defs: Hash[Symbol, Hir::Def]?
    # @rbs @hints: Hir::Hints?
    # @rbs @kinds: Hir::Kinds?
    # @rbs @def_names: Hash[Hir::Def, String]
    # @rbs @defined: Hash[Hir::Def, bool]
    # @rbs @block_names: Hash[Hir::Block, String]
    # @rbs @site_cells: Hash[untyped, String]
    # @rbs @path_cells: Hash[untyped, Hash[Array[Symbol], String]]
    # @rbs @self_cells: Hash[untyped, SelfCells]

    # A scope that an eval runs inside: the names of its locals in Env
    # order, and the enclosing scope. It is used in place of a block's
    # Function, so a name that the string did not declare resolves to its
    # slot in the calling scope.
    class Outer
      # @rbs @slot_of: Hash[Symbol, Integer]

      attr_reader :outer #: Outer?

      #: (Array[Symbol] names, ?Outer? outer) -> void
      def initialize(names, outer = nil)
        @slot_of = names.each_with_index.to_h
        @outer = outer
      end

      #: () -> nil
      def meta = nil

      # A scope that an eval runs inside keeps its locals open, so a `&b`
      # in it is a Proc, never the raw block (`Params#raw_block?`).
      #: () -> nil
      def raw_block = nil

      # A scope that an eval runs inside is already compiled, and its
      # captures are already recorded. The eval keeps its own table, and
      # the walk stops here.
      #: (Symbol _name, Integer _depth, write: bool) -> nil
      def capture(_name, _depth, write:) = nil

      # Its body is not available, so no local counts as bound twice.
      #: () -> Hash[Symbol, Integer]
      def bindings = Hash.new(0)

      #: (untyped node) -> Integer
      def slot_index(node)
        @slot_of.fetch(node.name) { raise ArgumentError, "#{node.name} is not a local of the scope this eval runs in" }
      end
    end

    class Refused < Zr::Refused; end

    # The Symbol Value for `id`: the id shifted above the tag that the
    # kernel reads (lib/zr/runtime/kernel/object.rb).
    #: (Integer id, Integer tag) -> Integer
    def self.symbol_value(id, tag) = (id << 8) | tag

    # `fixed`: the ids that this lowering's code has as immediates (the
    # kernel's), or nil when the lowering owns the table.
    attr_reader :program #: Hir::Program
    attr_reader :unit #: nil
    attr_reader :symbols #: Machine::Symbols?
    attr_reader :data #: Array[Obj::Datum]
    attr_reader :functions #: Array[IR::Function]
    attr_reader :file #: String
    attr_reader :warnings #: Array[String]
    attr_reader :fixed #: Hash[String, Integer] | Hash[String?, Integer] | nil

    # The id of the prism node that `node` came from, or 0. The ids are
    # those of the file that is lowering now (`@ids`): the program's main
    # file, or a unit. A unit's ids go with its tree (`spent`).
    #: (untyped node) -> Integer
    def node_id(node)
      @ids&.[](node) || 0
    end

    # Gives `made` (a node that the lowering builds for `node`) the same
    # node id as `node`, and the same kinds of operands.
    #: [T < Object] (T made, untyped node) -> T
    def noted(made, node)
      ids = @ids
      ids[made] ||= ids[node] if ids&.key?(node)
      kinds.adopt(made, node)
      made
    end

    # Whether the program uses TracePoint, so its own code fires events.
    #: () -> bool
    def traced?
      @program.traced ? true : false
    end

    # True in the core library and in an extension's Ruby part. Both are
    # runtime code, so `Primitive` resolves there.
    #: () -> bool?
    # Whether `new` is a send of Class#new, as CRuby compiles it without
    # its specialized instructions (opt_new): an eval compiled while
    # RubyVM::InstructionSequence.compile_option turns them off.
    #: () -> bool
    def plain_new? = @plain_new

    def internal?
      @internal || @unit_internal
    end

    # True in an extension's Ruby part: a port of a library that ruby
    # writes in C or in Ruby, never one of the core's own classes.
    #: () -> bool
    def extension?
      @unit_internal && !@internal ? true : false
    end

    # True in a unit of eval support (a hidden unit): the compiler that a
    # program carries. ruby's compiler is C, so what the program redefines
    # or traces must not reach this code either.
    #: () -> bool?
    def support?
      @unit_hidden
    end

    # True in the part of eval support that stands for ruby's compiler:
    # zr's own files and the parser. The other files that it carries are
    # ruby's library (json's common.rb), which a program can require.
    #: () -> bool
    def compiler?
      support? && file.b.match?(COMPILER_FILES) ? true : false
    end

    COMPILER_FILES = %r{\A#{Regexp.escape(Paths::ROOT.b)}/(?:lib/zr/|vendor/ruby/lib/ruby/gems/[^/]+/gems/prism-)}
    private_constant :COMPILER_FILES

    # The builtin classes that the kernel sets at boot, each with its
    # global slot. The core library reads them directly from the slot, as
    # CRuby's C reads rb_cInteger. So a constant that a program defines
    # never replaces one, and no read walks the constant tables.
    #: () -> Hash[Symbol, String]
    def self.boot_classes
      Session.current.memo(:boot_classes) do
        # Each match has both groups.
        main = File.read(File.join(Paths::RUNTIME, "kernel/main.rb"))
        pairs = main.scan(/zr_boot_name\((G_\w+), Machine\.id\(:(\w+)\)\)/) #: Array[[String, String]]
        pairs.to_h { |slot, name| [name.to_sym, slot] }
      end
    end

    # The slot for a bare constant `name` in the core library, or nil.
    #: (Symbol name) -> String?
    def boot_class_slot(name) = @internal ? Lower.boot_classes[name] : nil

    # `internal` marks the core library: a backtrace shows its methods as
    # builtins, and its blocks and bodies have no backtrace entry. `ext`
    # marks a program that is one extension file, compiled alone; it is
    # internal as a one-unit program. `kind` is `:top` for a loaded file
    # (its toplevel is a file's, not a program's): it starts no program
    # and prints no parse warning.
    # `script` is the number of an eval's kept spots (Zr::Eval#kept_script),
    # or 0.
    # @rbs program: Hir::Program
    # @rbs kernel: Machine::Description | Machine::Lower
    # @rbs symbols: Machine::Symbols?
    # @rbs entry: String
    # @rbs internal: bool
    # @rbs ext: bool
    # @rbs kind: Function::kind
    # @rbs outer: Outer?
    # @rbs target: Target
    # @rbs fixed: Hash[String, Integer] | Hash[String?, Integer] | nil
    # @rbs units: Cache::Unit?
    # @rbs plain_new: bool
    # @rbs script: Integer
    # @rbs return: void
    def initialize(program, kernel, symbols, entry: "zr_toplevel", internal: false, ext: false, kind: :main, outer: nil,
                   target: Target.default, fixed: nil, units: nil, plain_new: false, script: 0)
      @plain_new = plain_new
      @script = script
      @program = program
      @ids = program.node_ids
      @kernel = kernel
      @target = target
      @symbols = symbols
      @fixed = fixed
      @units = units
      @unit_keys = nil
      @entry = entry
      @internal = internal
      @ext = ext
      @unit_internal = ext
      @kind = kind
      @outer = outer
      @file = program.file
      @warnings = program.warnings || []
      @data = []
      @metas = {}
      @functions = []
      open_unit
    end

    # Each unit is independent. Every name in it starts with its own
    # prefix and uses its own counters, so a file gets the same names
    # whatever was compiled before it. The program's main file keeps the
    # entry that it was given.
    #: (?String prefix, ?Hir::node? body) -> void
    def open_unit(prefix = @entry, body = nil)
      close_pool
      @prefix = prefix
      @next = 0
      @lits = 0
      @sites = 0
      @pool = []
      @pool_at = {}
      @spelled = {}
      @file_bytes = {}
      @keyword_tables = {}
      # The unit's own tree (a site can inline a def from it,
      # `Function::Inline`), the function name of each def, and the cells
      # that a site and its inlined copies share.
      @unit_body = body
      @unit_defs = nil
      @inline_defs = nil
      @hints = nil
      @kinds = nil
      @def_names = {} #: Hash[Hir::Def, String]
      @def_names.compare_by_identity
      @defined = {} #: Hash[Hir::Def, bool]
      @defined.compare_by_identity
      @block_names = {} #: Hash[Hir::Block, String]
      @block_names.compare_by_identity
      @site_cells = {} #: Hash[untyped, String]
      @site_cells.compare_by_identity
      @path_cells = {} #: Hash[untyped, Hash[Array[Symbol], String]]
      @path_cells.compare_by_identity
      @self_cells = {} #: Hash[untyped, SelfCells]
      @self_cells.compare_by_identity
    end

    # The def in this unit that a send of `name` can inline, or nil. It
    # must be the only def of that name in the unit, with a shape that
    # `Function::Inline` accepts. The name is only a guess at the callee;
    # the site's cell decides at run time.
    #: (Symbol name) -> Hir::Def?
    def inline_def(name)
      defs = @inline_defs ||= Function::Inline.candidates(unit_defs.keys)
      defs[name]
    end

    # What the names in this unit tell of the methods that its calls find.
    #: () -> Hir::Hints
    def hints = @hints ||= Hir::Hints.new(@unit_body)

    # Which kinds of numbers the unit's operators get. The runtime's own
    # code is not read: its operators count and index.
    #: () -> Hir::Kinds
    def kinds = @kinds ||= Hir::Kinds.new((@unit_body unless internal? || support?), hints)

    # Whether the def `node` is directly in a `class << self`, so its self is
    # a class or a module.
    #: (Hir::Def node) -> bool
    def singleton_def?(node) = unit_defs[node] || false

    # The defs in this unit's tree, each with whether it is a
    # `singleton_def?`.
    #: () -> Hash[Hir::Def, bool]
    def unit_defs
      @unit_defs ||= begin
        defs = {} #: Hash[Hir::Def, bool]
        defs.compare_by_identity
        Function::Inline.each_def(@unit_body) { |d, singleton| defs[d] = singleton }
        defs
      end
    end
    private :unit_defs

    # The function name of the def `node`. It is made once, whether the
    # def or a site that inlines it needs it first.
    #: (Hir::Def node) -> String
    def def_name(node)
      @def_names[node] ||= "#{@prefix}_def_#{number}_#{node.name.to_s.gsub(/[^A-Za-z0-9_]/, "")}"
    end

    # The cell of the site `node`, shared by every lowering of the node.
    # The def's own function and each inlined copy read one cell, which
    # the def's run fills.
    #: (untyped node, String prefix, Integer bytes) -> String
    def site_cell(node, prefix, bytes)
      @site_cells[node] ||= cache_cell(prefix, bytes)
    end

    # The names of the instance variables that the code of a scope reads and
    # writes, each with its row, and the scope's cache entries
    # (`Function::Ivars`).
    # @rbs skip -- typed in sig/zr/lower/nested.rbs
    SelfCells = Struct.new(:rows, :cells)

    # The cache entry with the instance variable `name` of the self of
    # `scope`, a def, a block or a file, and its row there. All code of the
    # scope shares the entry, and so does each inlined copy.
    #: (untyped scope, Symbol name) -> [String, Integer]
    def ivar_row(scope, name)
      cells = @self_cells[scope] ||= SelfCells.new({}, [])
      k, row = (cells.rows[name] ||= cells.rows.size).divmod(Function::Ivars::ROWS)
      cells.cells[k] ||= "#{@prefix}_cell_self_#{number}"
      [cells.cells[k], row]
    end

    # The cache entries of `ivar_row` as data. A scope's names are known only
    # after all code of the unit is lowered.
    #: () -> void
    def close_self_cells
      head = layout("SelfCache").size
      row = layout("SelfIvar").size
      @self_cells&.each_value do |cells|
        cells.cells.each_with_index do |name, k|
          rows = [cells.rows.size - (k * Function::Ivars::ROWS), Function::Ivars::ROWS].min #: Integer
          @data << Obj::Datum.new(name, :bss, head + (rows * row), align: 8)
        end
      end
      @self_cells&.clear
    end
    private :close_self_cells

    # The cell of the constant `path` for every read of it in `scope`.
    #: (untyped scope, Array[Symbol] path, Integer bytes) -> String
    def path_cell(scope, path, bytes)
      (@path_cells[scope] ||= {})[path] ||= cache_cell("cc", bytes)
    end

    # The fixed id of `name`, or nil. An id is fixed for a name of the
    # kernel, or for any name in a lowering that owns the table (an eval in
    # a running program). For nil, the link numbers the name, and the
    # caller emits a word and a relocation.
    #: (String | Symbol name) -> Integer?
    def fixed_id(name)
      fixed = @fixed
      # A lowering with no fixed ids owns its symbol table.
      symbols = @symbols #: Machine::Symbols
      return symbols.id(name) unless fixed

      fixed[name.to_s]
    end

    # The word in this unit's pool for `name` under `kind`, as `[the
    # pool's name, its offset]`. A unit's code loads it, so the code does
    # not contain a number that depends on the compile order.
    #: (Obj::reloc_kind kind, String | Symbol name) -> [String, Integer]
    def pool_word(kind, name)
      row = [kind, name.to_s] #: [Obj::reloc_kind, String]
      at = @pool_at[row] ||= (@pool << row).size - 1
      ["#{@prefix}_pool", at * 8]
    end

    # The pool as data: one zero word per entry, each with the relocation
    # that tells the link what to write there. The unit's other data that
    # is complete only now goes with it.
    #: () -> void
    def close_pool
      close_self_cells
      return if @pool.nil? || @pool.empty?

      relocs = @pool.each_with_index.map { |(kind, name), i| Obj::Reloc.new(i * 8, kind, name) }
      @data << Obj::Datum.new("#{@prefix}_pool", :data_const, "\0".b * (@pool.size * 8), relocs: relocs, align: 8)
      @pool = []
      @pool_at = {}
    end

    # The code that an earlier build kept under `key`, with its data added
    # to this build's data.
    #: (String? key) -> Array[Obj::Code]?
    def taken(key)
      kept = key && @units&.take(key) or return nil

      @data.concat(kept[1])
      kept[0]
    end

    # A read-only table of words. A word given as a name becomes the
    # program's id for it, or the Symbol Value of that id when `tagged`.
    # A fixed id is written directly; other ids are words that the link
    # fills.
    #: (String name, Array[Integer | String | Symbol | nil] words, ?section: Obj::section, ?tagged: bool) -> String
    def id_table(name, words, section: :text_const, tagged: false)
      relocs = [] #: Array[Obj::Reloc]
      filled = words.each_with_index.map do |word, i| #$ Integer
        next word if word.is_a?(Integer)
        next 0 if word.nil?

        id = fixed_id(word)
        next(tagged ? Lower.symbol_value(id, const("SYMBOL_TAG")) : id) if id

        relocs << Obj::Reloc.new(i * 8, tagged ? :symval : :symid, word.to_s)
        0
      end
      @data << Obj::Datum.new(name, section, filled.pack("q<*"), relocs: relocs, align: 8)
      name
    end

    # The values of an Array or Hash literal that contains only literals, as
    # data (lib/zr/runtime/kernel/literal.rb): the table of their words, and
    # the text of its Strings, if it has any. A value is its word, or a name
    # whose Symbol the link writes, or the bytes of a String with its word:
    # the word gets the place of the bytes here. The runtime writes to a
    # table that has frozen Strings.
    #: (Array[Integer | Symbol | [String, Integer]] values) -> [String, String?]
    def literal_table(values)
      text = "".b
      places = {} #: Hash[String, Integer]
      fresh = const("LITERAL_NEW")
      written = false
      words = values.map do |value| #$ Integer | Symbol
        next value unless value.is_a?(Array)

        bytes, word = value #: [String, Integer]
        at = places[bytes] || text.bytesize
        text << bytes if places[bytes] != at
        places[bytes] = at
        written ||= word.nobits?(fresh)
        word | (at << const("LITERAL_AT_SHIFT"))
      end
      name = "#{@prefix}_lit_#{@lits}"
      @lits += 1
      id_table(name, words, section: written ? :data : :text_const, tagged: true)
      [name, (literal(text) unless places.empty?)]
    end

    # `[functions, data]`: the program's toplevel, then one function
    # per required file, each with its own file name for backtraces.
    #
    # With a block, each function goes to the block after its file is
    # lowered, and the result is the block's return values. So a program
    # of a thousand files never has all of their IR in memory at once.
    #: () ?{ (IR::Function) -> Obj::Code } -> [Array[IR::Function | Obj::Code], Array[Obj::Datum]]
    def run(&finish)
      finished = [] #: Array[Obj::Code]
      lower_top
      close_pool
      finished.concat(finished_functions(&finish)) if finish
      (@program.units || []).each_with_index do |u, i|
        unless finish
          enter_unit(u, i)
          next lower_body(u)
        end

        key = unit_keys[i]
        finished.concat(taken(key) || unit_code(u, i, key) { |functions| functions.map(&finish) })
        spent(u)
      end
      leave_units
      [finish ? finished : @functions, @data]
    end

    # The indexes of the units whose code no earlier build kept. `keep_unit`
    # makes one of them for the cache, in a process of its own, and `run` then
    # takes it from there.
    #: () -> Array[Integer]
    def uncached
      units = @units or return []
      unit_keys.each_index.select { |i| (key = unit_keys[i]) && !units.kept?(key) }
    end

    # Makes the code of the unit at `index` and keeps it in the cache, and
    # only there. The block finishes the functions of the unit.
    #: (Integer index) { (Array[IR::Function]) -> Array[Obj::Code] } -> void
    def keep_unit(index, &)
      from = @data.size
      unit_code(@program.units[index], index, unit_keys[index], &)
      @data.slice!(from..)
      leave_units
    end

    # The key of each unit in the cache, or nil for one that has none.
    #: () -> Array[String?]
    def unit_keys
      units = @units
      @unit_keys ||= (@program.units || []).each_with_index.map { |u, i| units&.key(u, unit_entry(i)) }
    end
    private :unit_keys

    # Lowers `u`, the unit at `index`, and keeps its code under `key`. The
    # block finishes its functions. Its data goes to this build's data.
    #: (Hir::Unit u, Integer index, String? key) { (Array[IR::Function]) -> Array[Obj::Code] } -> Array[Obj::Code]
    def unit_code(u, index, key)
      enter_unit(u, index)
      from = @data.size
      lower_body(u)
      close_pool
      made = yield @functions
      @functions = []
      @units&.keep(key, made, @data[from..]) if key
      made
    end
    private :unit_code

    # The program's toplevel alone, as `run` lowers it first: its
    # `[functions, data]`. With `lower_unit`, a caller can lower the units
    # one at a time, in any order (`Cache::Lowering::EvalSupport`): each unit uses its own
    # names and counters, so its code is the same as in `run`. The pool
    # closes at the end of each, where `run` puts it.
    #: () -> [Array[IR::Function], Array[Obj::Datum]]
    def lower_entry
      sliced do
        lower_top
        close_pool
      end
    end

    # The unit at `index` of the program, as `run` lowers it: its
    # `[functions, data]`.
    #: (Integer index) -> [Array[IR::Function], Array[Obj::Datum]]
    def lower_unit(index)
      u = @program.units[index]
      sliced do
        enter_unit(u, index)
        lower_body(u)
        close_pool
      ensure
        leave_units
      end
    end

    # Lowers the program's toplevel into its entry function.
    #: () -> void
    def lower_top
      open_unit(@entry, @program.body)
      Function.new(self, @entry, @program.locals, @program.body, nil, @kind, outer: @outer).lower
    end

    # Makes `u`, the unit at `index`, the one that the lowering reads: its
    # file, warnings and node ids, and its own names and counters.
    #: (Hir::Unit u, Integer index) -> void
    def enter_unit(u, index)
      @file = u.file
      @warnings = u.warnings || []
      @unit_internal = u.internal
      @unit_hidden = u.hidden
      @ids = u.node_ids
      @unit_source = u.source
      open_unit(unit_entry(index), u.body)
    end

    # Lowers the body of `u`, which `enter_unit` entered.
    #: (Hir::Unit u) -> void
    def lower_body(u)
      # A unit keeps its locals until `spent`.
      locals = u.locals #: Array[Symbol]
      Function.new(self, @prefix, locals, u.body, nil, :top).lower
    end

    # Returns the lowering to the program's own file after its units, and
    # closes the last unit's pool.
    #: () -> void
    def leave_units
      open_unit
      @ids = @program.node_ids
      @unit_internal = @ext
      @unit_hidden = false
      @file = @program.file
      @warnings = @program.warnings || []
    end
    private :lower_top, :enter_unit, :lower_body, :leave_units

    # The functions and data that the block adds. Each is a copy: a slice
    # (`@data[data..]`) shares the whole buffer of the array, and eval
    # support's 411 slices kept 0.9 GB for the collector to mark.
    #: () { () -> void } -> [Array[IR::Function], Array[Obj::Datum]]
    def sliced
      functions = @functions.size
      data = @data.size
      yield
      # Each index is in range, so no element is nil.
      made = @functions.values_at(functions...@functions.size) #: Array[IR::Function]
      added = @data.values_at(data...@data.size) #: Array[Obj::Datum]
      [made, added]
    end
    private :sliced

    # Releases a unit after its code is made and cached. Only the
    # lowering reads its tree, locals and source, and the cache already
    # has the source for its key. A self-compile lowers about 4,000
    # units, and keeping every tree to the end of the build is most of
    # what the collector marks on each pass.
    #
    # Only the streaming path releases. Without a block, `run` returns
    # all functions at once, and the caller can be a test that lowers a
    # program and then dumps it.
    #: (Hir::Unit unit) -> void
    def spent(unit)
      unit.body = nil
      unit.node_ids = nil
      unit.locals = nil
      unit.source = nil
    end

    # The last line of the current unit's file, or 0. A file's bytes need
    # not be valid in its encoding.
    #: () -> Integer
    def unit_end
      bytes = @unit_source&.b or return 0

      bytes.count("\n") + (bytes.end_with?("\n") ? 0 : 1)
    end

    # The prefix of each function name in the current unit.
    #: () -> String
    def entry = @prefix

    # A unit's toplevel entry. For a file in eval support, it is the
    # entry that eval support already built. Otherwise it is a name made
    # from this lowering's entry and the file. The name uses the file,
    # not the position in the program, so a unit's names and code do not
    # change when a file is added before it. The name includes the entry
    # because the core library is lowered one file at a time, and each
    # lowering contains its own copy of what it requires. Two copies of
    # one file must be two symbols.
    #: (Integer | String index) -> String
    def unit_entry(index)
      return index if index.is_a?(String)

      self.class.entry_of(@entry, index, @program.units[index]&.file)
    end

    # The entry of the unit at `index` and `file`, in a program lowered
    # from `entry`.
    #: (String entry, Integer index, String? file) -> String
    def self.entry_of(entry, index, file)
      return "#{entry}_unit_#{index}" unless file&.start_with?("/")

      "zr_u#{Digest::SHA256.hexdigest("#{entry}\0#{Paths.shown(file)}")[0, 16]}"
    end

    # Every unit's entry, in order. A require or an autoload refers to
    # its target by this entry, so the entries are an input of each
    # unit's bytes (`Cache::Unit`).
    #: (String entry, Array[Hir::Unit]? units) -> Array[String]
    def self.entries_of(entry, units) = (units || []).each_with_index.map { |u, i| entry_of(entry, i, u.file) }

    # Whether the code goes to the wasm backend, where the preemption
    # count is the clock (lib/zr/runtime/kernel/send.rb).
    def wasm? = @target.arch == :wasm32

    # The FrameMeta kind of a function of `kind` in this lowering.
    #: (Function::kind kind) -> String
    def frame_kind(kind)
      return Function::KINDS.fetch(kind) unless internal?

      kind == :def ? "KIND_BUILTIN" : "KIND_HIDDEN"
    end

    #: (String name) -> Integer
    def const(name)
      @kernel.const_for(name) or raise ArgumentError, "the kernel declares no #{name}"
    end

    #: (String name) -> Machine::Layout
    def layout(name)
      @kernel.struct_for(name) or raise ArgumentError, "the kernel declares no #{name}"
    end

    # Whether `word` is an immediate and not a cell, as the kernel
    # defines it (lib/zr/runtime/kernel/value.rb).
    #: (Integer word) -> bool
    def immediate?(word) = @kernel.immediate?(word)

    # The kernel def named `name`, with the signature a call needs.
    #: (String name) -> Machine::Def
    def kernel_def(name)
      @kernel.def_for(name) or raise ArgumentError, "the kernel declares no #{name}"
    end

    #: (untyped node, String message) -> bot
    def refuse(node, message)
      raise Refused, "#{@file}:#{node.line}: #{message}"
    end

    # A form of Ruby that zr does not support yet, at the node's line.
    #: (untyped node, ?String form) -> bot
    def unsupported(node, form = Refused.form_of(node))
      raise Refused.unsupported(form, file: @file, line: node.line)
    end

    # A read-only string literal, as data in this unit.
    #: (String bytes) -> String
    def literal(bytes)
      name = "#{@prefix}_lit_#{@lits}"
      @lits += 1
      @data << Obj::Datum.new(name, :text_const, bytes.b, align: 1)
      name
    end

    # The slot of a regexp or range literal site in the runtime's table,
    # when this lowering owns the counter.
    #: () -> Integer
    def literal_index
      symbols = @symbols #: Machine::Symbols
      symbols.site
    end

    # The pool word for this unit's next literal site, or nil when the
    # lowering owns the counter and can take a slot now. A site is a
    # location, not a name, so each call takes its own pool entry.
    #: () -> [String, Integer]?
    def pool_site
      return nil unless @fixed

      at = @pool.size
      @pool << [:site, "#{@prefix}##{@sites}"]
      @sites += 1
      ["#{@prefix}_pool", at * 8]
    end

    # The bytes of a cache line. A send's cell (CallCache) has this size.
    LINE = 64

    # A zeroed cell of `bytes` for one site's cache (lib/zr/runtime/kernel/cache.rb).
    # Its name includes the site count, so two lowerings that share a
    # symbol table never make the same cell name. A cell of a whole cache
    # line starts on one, so a send reads one line of its cell.
    #: (String prefix, Integer bytes) -> String
    def cache_cell(prefix, bytes)
      name = "#{@prefix}_cell_#{prefix}_#{number}"
      @data << Obj::Datum.new(name, :bss, bytes, align: (bytes % LINE).zero? ? LINE : 8)
      name
    end

    # The current unit's file name as a build writes it (`Paths.shown`),
    # and as bytes in the object.
    #: () -> String
    def shown_file = Paths.shown(@file)
    #: () -> String
    def file_bytes = @file_bytes[@file] ||= literal(shown_file)

    # The FrameMeta of function `fn`. It is writable, because the runtime
    # fills in the owner and name at definition. A class body's name is
    # the class's, set here. A def or block contains its arity and its
    # parameter entries, and a block contains its function, so a Proc
    # finds both. The scope's own words come in `words`; the file, the
    # unit's flags and the tables are this lowering's.
    # @rbs fn: String
    # @rbs kind: String
    # @rbs words: Machine::FrameWords
    # @rbs name: Integer | String | Symbol
    # @rbs parent: String?
    # @rbs params: Hir::Params?
    # @rbs locals: Array[Symbol]
    # @rbs doubles: Array[Integer]
    # @rbs twin: String?
    # @rbs lexical: String?
    # @rbs return: String
    def meta(fn, kind, words, name: 0, parent: nil, params: nil, locals: [], doubles: [], twin: nil, lexical: nil)
      layout = layout("FrameMeta")
      file = file_bytes
      bytes = ("\0" * layout.size).b
      word = ->(field, value) { bytes[layout.fields.fetch(field).first, 8] = [value].pack("q<") }
      word.call("name", name.is_a?(Integer) ? name : (fixed_id(name) || 0))
      word.call("file_len", internal? ? 0 : shown_file.bytesize)
      word.call("kind", const(kind))
      word.call("hidden", @unit_hidden ? 1 : 0)
      word.call("evaled", @kind == :eval ? 1 + @script : 0)
      words.each_word(&word)
      relocs = [Obj::Reloc.new(layout.fields.fetch("file").first, :abs64, file)]
      relocs << Obj::Reloc.new(layout.fields.fetch("name").first, :symid, name.to_s) if !name.is_a?(Integer) && !fixed_id(name)
      relocs << Obj::Reloc.new(layout.fields.fetch("parent").first, :abs64, parent) if parent
      relocs << Obj::Reloc.new(layout.fields.fetch("params").first, :abs64, param_table(fn, params)) if params
      relocs << Obj::Reloc.new(layout.fields.fetch("locals").first, :abs64, local_table(fn, locals, doubles))
      # A scope's captures are known only after its body is lowered, so
      # the caller writes that table later (`captures_table`), by this name.
      relocs << Obj::Reloc.new(layout.fields.fetch("captures").first, :abs64, "zr_captures_#{fn}")
      relocs << Obj::Reloc.new(layout.fields.fetch("fn").first, :abs64, fn) if kind == "KIND_BLOCK" || kind == "KIND_HIDDEN"
      relocs << Obj::Reloc.new(layout.fields.fetch("twin").first, :abs64, twin) if twin
      relocs << Obj::Reloc.new(layout.fields.fetch("lexical").first, :abs64, lexical) if lexical
      name = "zr_meta_#{fn}"
      @data << (@metas[name] = Obj::Datum.new(name, :data, bytes, relocs: relocs, align: 8))
      name
    end

    # The rescue clauses that each node of `fn` runs in, as data that its
    # FrameMeta `rescues` points at. CRuby runs a clause in a frame of its
    # own, so a caller list counts one level for each clause, and the
    # scope under it reports the line of the clause's `begin`
    # (zr_frame_levels). The table has the count, then a word for each
    # clause, innermost first for each node: the node id in the high half
    # and the `begin` line in the low half, sorted by node.
    #: (String fn, Hash[Integer, Array[Integer]] rows) -> void
    def rescues_table(fn, rows)
      words = rows.sort.flat_map { |node, lines| lines.map { |line| (node << 32) | (line & 0xffffffff) } }
      table = id_table("zr_rescues_#{fn}", [words.size, *words])
      offset = layout("FrameMeta").fields.fetch("rescues").first
      @metas.fetch("zr_meta_#{fn}").relocs << Obj::Reloc.new(offset, :abs64, table)
    end

    # What a traced build keeps of the scopes in a scope: the lines of
    # their :line events, and their metas, in the order they finished.
    # @rbs skip -- typed in sig/zr/lower/nested.rbs
    Nested = Struct.new(:lines, :children)

    # The :line events of the scope `fn` as data that its FrameMeta
    # `lines` points at: the count of its own events and their lines, then
    # the count and lines of the events of the scopes in it. Its
    # `children` points at the count of the scopes written directly in it
    # and their metas, as RubyVM::InstructionSequence#each_child gives
    # them.
    #: (String fn, Array[Integer] own, Nested nested) -> void
    def lines_table(fn, own, nested)
      meta = @metas.fetch("zr_meta_#{fn}")
      fields = layout("FrameMeta").fields
      lines = id_table("zr_lines_#{fn}", [own.size, *own, nested.lines.size, *nested.lines])
      children = nested.children.each_with_index.map { |child, i| Obj::Reloc.new((i + 1) * 8, :abs64, child) }
      @data << Obj::Datum.new("zr_children_#{fn}", :data_const, [nested.children.size, *[0] * nested.children.size].pack("q<*"),
                              relocs: children, align: 8)
      meta.relocs << Obj::Reloc.new(fields.fetch("lines").first, :abs64, lines)
      meta.relocs << Obj::Reloc.new(fields.fetch("children").first, :abs64, "zr_children_#{fn}")
    end

    # For each scope that is being lowered, innermost last, what it keeps
    # of the scopes in it that finished lowering (Nested).
    #: () -> Array[Nested]
    def nested_scopes = @nested_scopes ||= []

    # The scope's locals as data: the count, then one name id for each,
    # in slot order. An eval and a Binding read the scope's names here. A
    # def that keeps some of them as doubles also has where each double is
    # (`Function::Numbers#double_offsets`).
    #: (String fn, Array[Symbol] locals, Array[Integer] doubles) -> String
    def local_table(fn, locals, doubles)
      id_table("zr_locals_#{fn}", [locals.size, *locals, *doubles])
    end

    # The scope's captures (outer locals) as data: the count, then a name
    # id and flags for each (1: the scope writes it, 2: the owner scope
    # binds it more than once). A block that uses `yield` (`yields`) ends
    # with one more entry, `yield` with flag 4. A Ractor reads them from a
    # block's meta to refuse a block that it cannot isolate, and to list
    # the captures.
    #
    # The order is ruby's. Ruby keys a block's outer variables by symbol,
    # in the order that the program first uses each name. zr's symbol ids
    # do not follow the program (the runtime used many names first), so
    # the entries follow the order of each local's first declaration.
    #: (String fn, Array[[Symbol, bool, bool]] rows, bool yields) -> String
    def captures_table(fn, rows, yields)
      rows = rows.sort_by { |local, _, _| @spelled.fetch(local, @spelled.size) }
      words = rows.flat_map { |local, written, rebound| [local, (written ? 1 : 0) | (rebound ? 2 : 0)] }
      words.push(:yield, 4) if yields
      id_table("zr_captures_#{fn}", [words.size / 2, *words])
    end

    # Each of `names` in the order the program first declares it.
    #: (Array[Symbol] names) -> Array[Symbol]
    def spell(names)
      names.each { |n| @spelled[n] ||= @spelled.size }
    end

    PARAM_KINDS = %i[req opt rest keyreq key keyrest block nokey noblock].each_with_index.to_h.freeze #: Hash[Symbol, Integer]

    # `Method#parameters` as data: the count, then a kind and a name id
    # for each parameter (0 for no name).
    #: (String fn, Hir::Params params) -> String
    def param_table(fn, params)
      # A repeated `_` binds a hidden local (Build#repeat_name), and
      # shows as `_`, as CRuby lists it.
      rows = params.rows.flat_map { |kind, name| [PARAM_KINDS.fetch(kind), name.is_a?(Symbol) && name.start_with?("%arg") ? :_ : name] }
      id_table("zr_params_#{fn}", [params.rows.size, *rows])
    end

    # A read-only table of symbol ids: the keywords of a def, or a call's
    # keywords after their count. All sites in the unit that pass the same
    # keys in the same order share one table, so a def's shape cell hits
    # for all of them.
    #: (Array[Integer | String | Symbol | nil] words) -> String
    def keyword_table(words)
      @keyword_tables[words] ||= id_table("#{@prefix}_kw_#{@keyword_tables.size}", words)
    end

    # Lowers a def now into a function, named for the site. A def is one
    # function however many times its site is lowered: an ensure body is
    # lowered once for each way out of it (Function::Regions#with_ensure).
    #: (Hir::Def node) -> String
    def define(node)
      name = def_name(node)
      unless @defined.key?(node)
        @defined[node] = true
        Function.new(self, name, node.locals, node.body, node, :def).lower
      end
      name
    end

    # Lowers a class, module or singleton class body into a function.
    #
    # A `class << self` body keeps `outer`, the Function that contains it,
    # as the parent of its frame metadata, so a `return` in it finds its
    # method. A class or module body keeps it as its lexical scope.
    #: (untyped node, Function outer) -> String
    def body(node, outer)
      kind = { Hir::ClassDef => :class, Hir::ModuleDef => :module, Hir::SingletonClassDef => :sclass }.fetch(node.class) #: Function::kind
      name = "#{@prefix}_body_#{number}_#{kind == :sclass ? "singleton" : node.name}"
      sclass = kind == :sclass
      Function.new(self, name, node.locals, node.body, node, kind, outer: (outer if sclass), lexical: (outer unless sclass)).lower
      name
    end

    # Lowers a block literal into a function. `outer` is the Function
    # that contains it. The block of a `define_method` call (`method`)
    # also gets its twin, if it can have one (`twin?`): the same body as a
    # function with the method signature (FrameMeta, `twin`).
    #: (Hir::Block node, Function outer, ?method: bool) -> String
    def block(node, outer, method: false)
      @block_names[node] ||= begin
        name = "#{@prefix}_blk_#{number}"
        twin = "#{name}_method" if method && twin?(node)
        Function.new(self, name, node.locals, node.body, node, :block, outer: outer, twin: twin).lower
        Function.new(self, twin, node.locals, node.body, node, :block, outer: outer, twin_of: name).lower if twin
        name
      end
    end

    # Whether a block can have a twin. A traced program reads every block
    # frame from its Proc. A scope inside the body would be lowered twice,
    # and a Binding or an eval is left to the block.
    #: (Hir::Block node) -> bool
    def twin?(node)
      !traced? && !internal? && !scopes?([node.params, node.body]) && !Hir::Locals.opens_locals?([node.params, node.body])
    end

    # Whether `node` contains a block, a lambda, a def or a body.
    #: (untyped node) -> bool
    def scopes?(node)
      case node
      when Hir::Block, Hir::Lambda, Hir::Def, Hir::ClassDef, Hir::ModuleDef, Hir::SingletonClassDef then true
      when Hir::Node, Array then Hir.any_child?(node) { |v| scopes?(v) }
      else false
      end
    end

    private

    # Sends the functions lowered since the last call to `finish`. The
    # lowering keeps none of them.
    #: () { (IR::Function) -> Obj::Code } -> Array[Obj::Code]
    def finished_functions(&)
      done = @functions.map(&)
      @functions = []
      done
    end

    # A new function number. Functions nest, so the count of finished
    # functions cannot identify them.
    #: () -> Integer
    def number
      @next += 1
    end
  end
end
