# frozen_string_literal: true

require_relative "../../lib/zr/hir"
require_relative "../../lib/zr/runtime/lib/zr/eval/world"
require_relative "../../lib/zr/eval/interpreter/evaluate"

module Zr
  class Eval
    # The runtime's part of the front end (runtime/lib/zr/eval/runtime.rb).
    # On CRuby the walk and the front end share ruby's own separators, and
    # the tests have no signals and no threads that could come in the middle.
    class Runtime
      def self.backstage = yield

      def self.parse_warning(text)
        verbose = text.start_with?(Hir::Build::Loader::VERBOSE_WARNING)
        Warning.warn("#{verbose ? text[1..] : text}\n") unless $VERBOSE.nil? || (verbose && !$VERBOSE)
      end
    end
  end

  module Test
    # Runs the tree-walking interpreter (lib/zr/eval/interpreter/tree.rb) on CRuby,
    # so its tests take milliseconds and build nothing. The interpreter
    # reaches the runtime only through `Eval::World`, whose methods call
    # the kernel. Here each one is plain Ruby over CRuby's own reflection.
    #
    # A cref is a Cref, and the lexical scope of the code that walks is
    # always the scope it was written in: CRuby cannot read a caller's
    # cref, so a walked block that `class_exec` runs keeps its own. A
    # Binding has one scope, its `local_variables`.
    #
    # zr pushes a frame for each node of walked code that calls the program
    # or raises, which the core methods that work on their caller read.
    # CRuby gives them this file's frame, so `walk_send` answers for them
    # from the walker's context (`frame_send`), and no line is known.
    module InterpreterWorld
      # A lexical scope: its module, the scope outside it, the default
      # visibility of a `def` (0 public, 1 private, 2 protected), and
      # whether `module_function` is on.
      Cref = Struct.new(:klass, :outer, :vis, :modfn)

      # The cref of a walked eval's caller: the top level, or the bodies
      # of `nesting`, outermost first.
      #: (?Array[Module] nesting) -> Cref
      def self.cref(nesting = [])
        nesting.reduce(Cref.new(::Object, nil, 0, false)) { |outer, mod| Cref.new(mod, outer, 0, false) }
      end

      # Walks `source` as `eval(source, scope)` would, under `nesting`.
      #: (String source, Binding scope, ?nesting: Array[Module], ?file: String, ?line: Integer) -> untyped
      def self.eval(source, scope, nesting: [], file: "(eval)", line: 1)
        Eval::Interpreter.evaluate(source, scope, file: file, line: line, self_: scope.receiver, cref: cref(nesting))
      end

      # What a FrameMeta tells of a scope: its kind (World::KINDS), the name
      # and the class of a method, the scope around it and its file.
      Meta = Struct.new(:kind, :name, :owner, :parent, :file) do
        # The method that the scope is in, or nil.
        #: () -> Meta?
        def method = kind == :def ? self : (parent&.method if %i[block eval].include?(kind))
      end

      # The locals of one scope, as an Env: the names, their values, and the
      # Env around it.
      class Env
        attr_reader :names #: Array[Symbol]
        attr_reader :outer #: (Env | Frame)?

        #: ((Env | Frame)? outer, Array[Symbol] names) -> void
        def initialize(outer, names)
          @outer = outer
          @names = names
          @values = [] #: Array[untyped]
        end

        #: (Integer i) -> untyped
        def [](i) = @values[i]
        #: (Integer i, untyped value) -> untyped
        def []=(i, value)
          @values[i] = value
        end
      end

      # The locals of a Binding's frame, read and written through it.
      class Frame
        attr_reader :names #: Array[Symbol]

        #: (Binding b) -> void
        def initialize(b)
          @binding = b
          @names = b.local_variables
        end

        #: () -> nil
        def outer = nil
        #: (Integer i) -> untyped
        def [](i) = @binding.local_variable_get(@names.fetch(i))
        #: (Integer i, untyped value) -> untyped
        def []=(i, value)
          @binding.local_variable_set(@names.fetch(i), value)
        end
      end

      # A `return` of a walked string, which `in_method` catches as the
      # method that called eval would return.
      RETURN = :walk_return

      # Runs the block as the body of a method that evals: a `return` in a
      # walked string returns its value from here.
      #: [T] () { () -> T } -> (T | untyped)
      def self.in_method(&) = catch(RETURN, &)

      # The `[$~, $_]` cell of a Binding's frame, read and written through
      # the Binding.
      class Svars
        NAMES = ["$~", "$_"].freeze

        #: (Binding b) -> void
        def initialize(b)
          @binding = b
        end

        #: (Integer i) -> untyped
        def [](i) = @binding.eval(NAMES.fetch(i))

        #: (Integer i, untyped value) -> untyped
        def []=(i, value)
          Thread.current[:walk_svar] = value
          @binding.eval("#{NAMES.fetch(i)} = Thread.current[:walk_svar]")
        end
      end

      # The modules of `cref`, innermost first, without the top level.
      #: (Cref cref) -> Array[Module]
      def self.lexical(cref)
        out = [] #: Array[Module]
        while cref&.outer
          out << cref.klass
          cref = cref.outer
        end
        out
      end

      # The plain Ruby `World`.
      module Methods
        CALLER = :caller_cref
        # A block with no locals around it, for a Binding of any self.
        BARE = proc { binding }

        def cref = CALLER
        def same?(a, b) = a.equal?(b) || a == CALLER || b == CALLER
        def cref_push(mod, outer) = Cref.new(mod, outer, 0, false)
        def cref_klass(cref) = cref.klass
        def cref_lexical(cref) = cref
        def walk_cref(here, _outer) = here
        def vm_stack_args(_ctx, _line, _n) = nil
        def rescue_meta(meta, _line) = meta
        def under(_ctx, _line) = yield

        PRIVATE = %i[initialize initialize_copy initialize_clone initialize_dup respond_to_missing?].freeze

        def definee(ctx, _line) = ctx.cref.klass

        def method_define(ctx, _line, owner, name, body, single, _cover) # rubocop:disable Metrics/ParameterLists -- World.method_define's
          cref = ctx.cref unless single || ctx.meta&.method
          owner.__send__(:define_method, name, &body)
          owner.singleton_class.__send__(:define_method, name, owner.instance_method(name)) if cref&.modfn
          case PRIVATE.include?(name) || cref&.modfn ? 1 : cref&.vis
          when 1 then owner.__send__(:private, name)
          when 2 then owner.__send__(:protected, name)
          end
        end

        def method_undef(ctx, _line, name) = ctx.cref.klass.__send__(:undef_method, name)
        def method_alias(ctx, _line, new_name, old_name) = ctx.cref.klass.__send__(:alias_method, new_name, old_name)

        def method_defined?(_ctx, _line, recv, name, explicit)
          singleton = recv.singleton_class
          (explicit ? singleton.public_method_defined?(name) : singleton.method_defined?(name) || singleton.private_method_defined?(name)) ||
            recv.__send__(:respond_to_missing?, name, !explicit)
        rescue ::TypeError
          recv.respond_to?(name, !explicit)
        end

        def require_hidden(path) = require(path)
        def errinfo = $!
        def walk_enter(_box) = nil
        def walk_leave(_outer) = nil
        def walk_box = nil
        def walk_meta(*scope, file:, **) = Meta.new(*scope.first(4), file)

        # The calls that read the frame of their caller.
        VISIBILITY = { public: 0, private: 1, protected: 2 }.freeze
        FRAME_SENDS = (%i[block_given? __method__ local_variables binding __dir__ module_function] + VISIBILITY.keys).freeze
        # The core methods that set or read their caller's `$~` or `$_`.
        TEXT_SENDS = %i[=~ !~ === ~ match scan sub sub! gsub gsub! index rindex byteindex byterindex [] slice slice!
                        start_with? partition rpartition last_match].freeze
        LINE_SENDS = %i[gets readline print].freeze

        def walk_send(ctx, _line, recv, name, args, kwargs:, blk:, private:, vcall: false, core: false, internal: false, new: false)
          return frame_send(ctx, name) if private && args.empty? && blk.nil? && FRAME_SENDS.include?(name)
          return ctx.cref.klass.autoload(*args) if private && name == :autoload
          return InterpreterWorld.lexical(ctx.cref) if name == :nesting && recv.equal?(::Module)
          return svar_send(ctx.svars, recv, name, args, blk) if svars?(recv, name)

          plain_send(recv, name, args, kwargs || {}, blk, private)
        rescue ::NoMethodError => e
          raise unless vcall && e.name == name && e.receiver.equal?(recv)

          raise ::NameError.new("undefined local variable or method '#{name}' for #{described(recv)}", name, receiver: recv)
        end

        # How the message of a NameError names `recv`.
        def described(recv)
          case recv
          when nil, true, false then recv.inspect
          when ::Class then "class #{recv}"
          when ::Module then "module #{recv}"
          else recv.equal?(::TOPLEVEL_BINDING.receiver) ? "main" : "an instance of #{recv.class}"
          end
        end

        def plain_send(recv, name, args, kwargs, blk, private) # rubocop:disable Metrics/ParameterLists -- the parts of a send
          private ? recv.__send__(name, *args, **kwargs, &blk) : recv.public_send(name, *args, **kwargs, &blk)
        end

        def frame_send(ctx, name)
          case name
          when :block_given? then !ctx.block.nil?
          when :__method__ then ctx.meta&.method&.name
          when :local_variables then walk_binding(ctx, 0).local_variables
          when :binding then walk_binding(ctx, 0)
          when :__dir__ then ctx.meta.file.start_with?("(eval") ? nil : ::File.dirname(ctx.meta.file)
          when :module_function then ctx.cref.modfn = true
          else
            ctx.cref.vis = VISIBILITY.fetch(name)
            ctx.cref.modfn = false
          end
        end

        def svars?(recv, name)
          LINE_SENDS.include?(name) ||
            (TEXT_SENDS.include?(name) && (::String === recv || ::Symbol === recv || ::Regexp === recv || recv.equal?(::Regexp)))
        end

        # A send of a method that sets and reads this frame's `$~` and `$_`:
        # the frame takes them from the walked code's cell first and gives
        # them back after. A block sees each match that the method makes
        # before it yields (`gsub { $1 }`).
        def svar_send(cell, recv, name, args, blk)
          $~ = cell[0]
          $_ = cell[1]
          inner = blk && proc do |*values|
            cell[0] = $~
            cell[1] = $_
            blk.call(*values)
          end
          recv.__send__(name, *args, &inner)
        ensure
          cell[0] = $~
          cell[1] = $_
        end

        def walk_yield(ctx, _line, args, kwargs)
          block = ctx.block or raise ::LocalJumpError, "no block given (yield)"
          kwargs ? block.call(*args, **kwargs) : block.call(*args)
        end

        def walk_super(ctx, _line, args, kwargs:, blk:, bare:)
          found = super_method(ctx)
          raise ::NoMethodError, "super called outside of method" unless ctx.meta&.method
          unless found
            message = "super: no superclass method '#{ctx.meta.method.name}' for #{described(ctx.self_)}"
            raise ::NoMethodError.new(message, receiver: ctx.self_)
          end

          found.bind_call(ctx.self_, *args, **(kwargs || {}), &blk)
        end

        def bare_super(_ctx, _line) = raise(::NoMethodError, "super called outside of method")
        def super_defined?(ctx, _line) = !super_method(ctx).nil?

        # The next method after the one of the walked code of `ctx`, or nil.
        def super_method(ctx)
          method = ctx.meta&.method or return nil
          chain = ctx.self_.singleton_class.ancestors
          chain.drop(chain.index(method.owner) + 1).each do |mod|
            return mod.instance_method(method.name) if mod.method_defined?(method.name, false) || mod.private_method_defined?(method.name, false)
          end
          nil
        end

        def splat(_ctx, _line, value) = [*value]
        def values(_ctx, _line, value) = ::Array.try_convert(value) || [value]
        def hash_update(_ctx, _line, hash, value) = hash.update(**value)
        def hash_store(_ctx, _line, hash, pairs) = pairs.each_slice(2) { |key, value| hash[key] = value }
        def interp(_ctx, _line, parts) = parts.join
        def interp_text(_ctx, _line, value) = "#{value}"
        def range(_ctx, _line, low, high, exclusive) = ::Range.new(low, high, exclusive)
        def ivar_get(ctx, _line, name) = ctx.self_.instance_variable_get(name)
        def ivar_set(ctx, _line, name, value) = ctx.self_.instance_variable_set(name, value)
        def ivar_defined?(obj, name) = obj.instance_variable_defined?(name)
        def block_pass(_ctx, _line, value) = value.nil? || value.is_a?(::Proc) ? value : value.to_proc
        def run_place(place, &) = ::Kernel.catch(place, &)

        def catches?(_ctx, _line, error, klass)
          raise ::TypeError, "class or module required for rescue clause" unless klass.is_a?(::Module)

          klass === error
        end

        def leave(_ctx, _line, place, value, kind)
          ::Kernel.throw(place, value)
        rescue ::UncaughtThrowError
          raise ::LocalJumpError, kind == :break ? "break from proc-closure" : "unexpected return"
        end

        def walk_return(_ctx, _line, value) = throw(RETURN, value)
        def walk_proc(proc, _self, _walked) = proc
        def lambda? = false
        def singleton_of(_ctx, _line, obj, _shown) = obj.singleton_class

        def env_table(names) = names
        def env(outer, names) = Env.new(outer, names)
        def env_get(env, index) = env[index]
        def env_set(env, index, value) = env[index] = value
        def env_names(env) = env.names
        def env_outer(env) = env.outer

        # A Binding of the walked code's self with copies of its locals.
        def walk_binding(ctx, _line)
          b = ctx.self_.instance_exec(&BARE)
          env = ctx.chain.first&.env
          while env
            env.names.each_with_index { |name, i| b.local_variable_set(name, env[i]) unless b.local_variable_defined?(name) }
            env = env.outer
          end
          b
        end

        def binding_walked(_b) = nil
        def binding_scopes(b) = [b.local_variables]
        def binding_env(b) = Frame.new(b)
        def binding_block(_b) = nil
        def binding_svars(b) = Svars.new(b)

        def binding_meta(b)
          name = b.eval("__method__") or return nil
          Meta.new(:def, name, b.receiver.method(name).owner, nil, nil)
        end

        def binding_parameters(b)
          name = b.eval("__method__") or return nil
          b.receiver.method(name).parameters
        end

        def coverage_begin(_path, _loaded) = nil
        def tracing? = false
        def walk_trace(_ctx, _line, _bit, value) = value
        def coverage_line(_row, _line, _jump) = nil
        def coverage_branch(_id) = nil

        # CRuby has no way to chill a String that exists.
        def chill(string) = string
        def path(string) = string

        def const_get(ctx, _line, name)
          found = InterpreterWorld.lexical(ctx.cref).find { |mod| mod.const_defined?(name, false) }
          found ? found.const_get(name, false) : ctx.cref.klass.const_get(name)
        end

        def const_defined?(ctx, _line, name)
          InterpreterWorld.lexical(ctx.cref).any? { |mod| mod.const_defined?(name, false) } || ctx.cref.klass.const_defined?(name)
        end

        def const_get_at(_ctx, _line, scope, name) = scope.const_get(name)
        def const_defined_at?(_ctx, _line, scope, name) = scope.const_defined?(name)
        def const_set(_ctx, _line, klass, name, value) = klass.const_set(name, value)
        def core(name) = ::Object.const_get(name)

        # The `class` and `module` keywords: open the constant, or define it.
        def class_define(_ctx, _line, base, name, sup, given, _scoped) # rubocop:disable Metrics/ParameterLists -- World.class_define's
          base.const_defined?(name, false) ? base.const_get(name, false) : base.const_set(name, Class.new(given ? sup : Object))
        end

        def module_define(_ctx, _line, base, name, _scoped)
          base.const_defined?(name, false) ? base.const_get(name, false) : base.const_set(name, Module.new)
        end

        def cvar_get(ctx, _line, name) = ctx.cref.klass.class_variable_get(name)
        def cvar_defined?(ctx, _line, name) = ctx.cref.klass.class_variable_defined?(name)
        def cvar_set(ctx, _line, name, value) = ctx.cref.klass.class_variable_set(name, value)

        def gvar_get(_ctx, _line, name) = ::TOPLEVEL_BINDING.eval(name.to_s)
        def gvar_defined?(_ctx, _line, name) = ::TOPLEVEL_BINDING.eval("defined?(#{name})")

        def last_match(svars) = svars[0]

        def backref(ctx, _line, kind, number)
          match = ctx.svars[0] or return nil

          case kind
          when :nth then match[number]
          when :pre then match.pre_match
          when :post then match.post_match
          else match.captures.compact.last
          end
        end

        def frozen_string(text, kind) = kind == 3 ? text.dup.freeze : -text
        def debug_string(text, _file, _line) = text.dup.freeze
        def created_at(string, _file, _line) = string
        # CRuby keeps no record of an alias that the walker can read.
        def alias_of(_name) = nil

        def gvar_set(ctx, _line, _shown, name, value)
          if name == :$~
            raise ::TypeError, "wrong argument type #{value.class} (expected MatchData)" unless value.nil? || value.is_a?(::MatchData)

            return ctx.svars[0] = value
          end
          ::TOPLEVEL_BINDING.local_variable_set(:__walk_value__, value)
          ::TOPLEVEL_BINDING.eval("#{name} = __walk_value__")
        end

        def gvar_alias(_ctx, _line, new_name, old_name) = ::TOPLEVEL_BINDING.eval("alias #{new_name} #{old_name}")
      end

      Eval::World.singleton_class.prepend(Methods)

      # The core helper that the front end sends for `/a#{b}/`
      # (lib/zr/runtime/core/regexp.rb), as plain Ruby: the fragments
      # joined, compiled with the literal's option bits.
      unless ::Regexp.respond_to?(:interpolated, true)
        ::Regexp.define_singleton_method(:interpolated) { |fragments, bits, _pinned| new(fragments.join, bits & 7).freeze }
      end
      # The same for a literal (`Regexp.literal`): the source in the
      # encoding that a flag letter pins, by its index.
      unless ::Regexp.respond_to?(:literal, true)
        ::Regexp.define_singleton_method(:literal) do |source, bits, pinned|
          new(pinned ? source.dup.force_encoding(::Encoding.list.fetch(pinned)) : source, bits & 7)
        end
      end
    end
  end
end
