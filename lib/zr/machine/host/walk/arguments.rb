# frozen_string_literal: true

module Zr
  module Machine
    class Host
      class Walk
        # The code that binds a def's or a block's arguments to its
        # parameters, as `Lower::Function::Params` emits it: the keywords
        # out of the argument vector, the arity check, what the call gave,
        # and then the defaults and the patterns.
        # @rbs module-self: Walk
        module Arguments
          # The ivars of Walk that this module reads (walk.rb):
          # @rbs @kern: untyped
          # @rbs @qnil: Integer
          # @rbs @qundef: Integer
          # @rbs @fns: Hash[untyped, untyped]
          # @rbs @owners: Hash[Hir::Params, Hash[Symbol?, [Symbol, Integer]]]
          # @rbs @record: Integer
          # @rbs @env_slots: Integer
          # @rbs @task_kw: ^(Integer) -> untyped
          # @rbs @task_set_kw: ^(Integer, untyped) -> untyped

          # The task's keyword words (kernel/send.rb): above KW_LENT the
          # word is a table; KW_MUT and KW_LENT, as 1, are a Hash in the
          # last argument, which the call built for itself or lends.
          KW_MUT = 2
          KW_LENT = 3

          private

          # The code that binds a def's `argc` arguments at `argv` in its
          # Frame. `fn` is the def's function: a `ruby2_keywords` method is
          # known by it (`zr_kw_undeclared`).
          def method_binder(p, s, fn)
            return general_binder(p, s, fn) if more_args?(s)

            plain_binder(p, s) || general_binder(p, s, fn)
          end

          # What a def marked `Primitive.attr! :more_args` gives for more
          # arguments than it declares: its receiver's `more_args` result
          # (`Lower::Function::Params#more_args`).
          MoreArgs = Data.define(:value)

          def more_args?(s) = s.internal? && !s.def_node.nil? && attributes(s.def_node).include?(:more_args)

          # The code that binds only required parameters, each a name of its
          # own: they are the scope's first locals, so the argument vector is
          # copied to them as it is.
          def plain_binder(p, s)
            names = p.required
            return unless p.plain? && names.all?(Symbol) && names.uniq.size == names.size && s.locals.first(names.size) == names

            arity = arity_check(p)
            block = block_store(p, s)
            at = @record
            slots = @env_slots
            open = s.in_env
            lambda do |f, argc, argv|
              t = task
              kw = @task_kw.call(t)
              unless kw.zero?
                @task_set_kw.call(t, 0)
                argc = @kern.zr_kw_undeclared(kw, argc, argv, 0)
              end
              arity.call(argc)
              if open
                env = f.env
                values = Memory.words(argv, argc)
                Memory.set_words(Memory.word(env + slots), values)
                values.each { |v| @kern.zr_env_barrier(env, v) unless immediate?(v) }
              else
                Memory.copy(f.rec + at, argv, argc * 8)
              end
              block&.call(f, f.blk)
            end
          end

          def general_binder(p, s, fn)
            keywords = keywords?(p)
            refuse = keywords ? keywords_check(p) : nil
            given = given_binder(p, s)
            arity = arity_check(p)
            rest_fn = p.rest? ? fn : 0
            # `**nil` refuses keywords before the count is checked, as
            # CRuby's setup_parameters_complex does (`Lower::Function::Params`).
            nokey = p.kwrest == :nokey
            more = more_args?(s) ? p.min_args + p.optional.size : nil
            name = more ? sym(s.def_node.name) : nil
            lambda do |f, argc, argv|
              t = task
              kw = @task_kw.call(t)
              @task_set_kw.call(t, 0)
              kwhash = nil
              mut = kw == KW_MUT ? 1 : 0
              if keywords
                if kw > KW_LENT
                  argc = @kern.zr_kw_tab_in(kw, argc, argv)
                  kw = 1
                end
                if kw != 0 && argc.positive?
                  argc -= 1
                  kwhash = Memory.word(argv + (argc * 8))
                end
              elsif kw != 0
                argc = @kern.zr_kw_undeclared(kw, argc, argv, rest_fn)
              end
              args = Memory.words(argv, argc)
              refuse&.call(kwhash) if nokey
              next MoreArgs.new(check(@kern.zr_more_args(f.self_, name, argc, argv, f.blk))) if more && argc > more

              arity.call(args.size)
              refuse&.call(kwhash) unless nokey
              given.call(f, args, kwhash, mut, f.blk)
            end
          end

          # The code that binds a block's arguments. A proc's parameters
          # take what they get (`loose`); a lambda's are a method's.
          def block_binder(p, s)
            keywords = keywords?(p)
            refuse = keywords ? keywords_check(p) : nil
            given = given_binder(p, s)
            arity = arity_check(p)
            rest_fn = p.rest?
            nokey = p.kwrest == :nokey
            nothing = p.names.empty? && p.plain? && !p.no_block?
            spread = p.spread?
            # Keywords given to a block stop a lone Array from spreading,
            # as in the lowering (`Lower::Function::Params`): keywords
            # that the block takes, or any keywords, even an empty `**h`,
            # given to a block that is not simple.
            guarded = spread && !p.simple?
            node = s.node
            lambda do |f, argc, argv, blk|
              strict = lambda_proc?(f.block_proc)
              t = task
              kw = @task_kw.call(t)
              @task_set_kw.call(t, 0)
              kwhash = nil
              mut = 0
              if keywords
                # A table's values become one Hash argument; a table of no
                # keywords (an empty `**h` at a yield) makes none.
                mut = kw == KW_MUT ? 1 : 0
                hashed = kw
                if kw > KW_LENT
                  argc = @kern.zr_kw_tab_in(kw, argc, argv)
                  hashed = @kern.zr_kw_hashed(kw)
                end
                if hashed != 0 && argc.positive?
                  argc -= 1
                  kwhash = Memory.word(argv + (argc * 8))
                end
              elsif kw != 0
                argc = @kern.zr_kw_undeclared(kw, argc, argv, rest_fn ? @fns[node].first : 0)
              end
              next arity.call(argc) if nothing && strict

              refuse&.call(kwhash) if nokey
              arity.call(argc) if strict
              keyworded = keywords ? kw > KW_LENT || (!kwhash.nil? && kwhash != @qnil) : guarded && kw != 0
              if spread && !strict && !keyworded
                out = f.stack.take(16)
                n = check(@kern.zr_block_args(argc, argv, 1, out, out + 8))
                argc = n >> 1
                argv = Memory.word(out)
              end
              refuse&.call(kwhash) unless nokey
              given.call(f, Memory.words(argv, argc), kwhash, mut, blk)
            end
          end

          def keywords?(p) = p.keywords.any? || !p.kwrest.nil?

          # The code that checks a count of arguments against the
          # parameters, and raises ArgumentError for a wrong one.
          def arity_check(p)
            min = p.min_args
            max = p.max_args || -1
            required = p.required_keywords
            names = required.empty? ? 0 : id_table(required) + 8
            lambda do |given|
              next if given >= min && (max.negative? || given <= max)

              check(@kern.zr_wrong_arity_kw(given, min, max, names, required.size))
            end
          end

          # The code that binds the parameters in ruby's order
          # (`Lower::Function::Params#bind_given`): what the call gave, then
          # the defaults, and at last the patterns, `(a, b)`.
          def given_binder(p, s)
            no_block = p.no_block?
            positional = positional_binder(p, s)
            keywords, defaults = keywords?(p) && p.kwrest != :nokey ? keywords_binder(p, s) : nil
            block = block_store(p, s)
            optional = optional_binder(p, s)
            patterns = pattern_binder(p, s)
            lambda do |f, args, kwhash, mut, blk|
              check(@kern.zr_no_block(blk)) if no_block
              given = positional.call(f, args)
              absent = [] #: Array[Symbol]
              absent = keywords.call(f, kwhash, mut) if keywords
              block&.call(f, blk)
              optional&.call(f, args, given)
              defaults&.each { |name, default| default.call(f) if absent.include?(name) }
              patterns&.call(f, args)
            end
          end

          # The code that binds `&block` to the Proc of the block given.
          def block_store(p, s)
            return unless p.block && !p.no_block? && owns?(p, p.block, [:block, 0])

            store = local_store(p.block, 0, s)
            ->(f, blk) { store.call(f, @kern.zr_block_proc(blk)) }
          end

          # The code of the required, rest and post parameters: missing ones
          # are nil, and extra ones are dropped, as a proc takes them. A
          # method and a lambda have checked the count before. Returns how
          # many optional parameters an argument is there for.
          def positional_binder(p, s)
            front = p.required.size
            back = p.post.size
            optional = p.optional.size
            required, post = required_stores(p, s)
            rest = rest_store(p, s)
            has_rest = p.rest?
            lambda do |f, args|
              given = (args.size - front - back).clamp(0, optional)
              front.times { |i| required[i]&.call(f, args.fetch(i, @qnil)) }
              start = front + given
              post_at = has_rest ? [args.size - back, start].max : start
              rest&.call(f, args[start...post_at] || [])
              back.times { |i| post[i]&.call(f, args.fetch(post_at + i, @qnil)) }
              given
            end
          end

          # The code that stores the argument of each required and each post
          # parameter, or nil for one that a repeated `_` before it owns. The
          # argument of a pattern goes to the pattern's hidden local.
          def required_stores(p, s)
            front = p.required.size
            required = p.required.each_with_index.map { |t, i| first?(p, t, i) ? local_store(Hir::Params.local(t), 0, s) : nil }
            post = p.post.each_with_index.map { |t, i| first?(p, t, front + i) ? local_store(Hir::Params.local(t), 0, s) : nil }
            [required, post]
          end

          # The code that binds the rest parameter to an Array of its
          # arguments.
          def rest_store(p, s)
            return unless p.rest? && owns?(p, p.rest, [:rest, 0])

            store = local_store(p.rest, 0, s)
            ->(f, list) { store.call(f, slots(f) { @kern.zr_ary_of(list.size, argv(f, list)) }) }
          end

          # The code of the optional parameters: a given argument binds its
          # slot, if the slot owns the name; a default is an assignment to
          # the name, as CRuby compiles it, so a repeated `_`'s default
          # reaches the first.
          def optional_binder(p, s)
            return if p.optional.empty?

            front = p.required.size
            steps = p.optional.each_with_index.map do |(name, default), i|
              store = local_store(name, 0, s)
              owned = owns?(p, name, [:opt, i])
              value = code(default, s)
              [owned ? store : nil, ->(f) { store.call(f, value.call(f)) }]
            end
            lambda do |f, args, given|
              steps.each_with_index do |(given_store, default), i|
                i < given ? given_store&.call(f, args[front + i]) : default.call(f)
              end
            end
          end

          # The code that takes the arguments of the patterns apart.
          def pattern_binder(p, s)
            patterns = p.patterns.map { |t| [code(Hir::Local.new(Hir::Params.local(t), 0, t.line), s), multi(t, s)] }
            return if patterns.empty?

            ->(f, _) { patterns.each { |whole, spread| spread.call(f, whole.call(f), Assign::UNSTAGED) } }
          end

          # Whether the parameter `target` at position `i` of the required
          # and post parameters is the first of its name: a repeated `_`
          # binds its first argument, as in ruby.
          def first?(p, target, i) = owns?(p, target, i < p.required.size ? [:req, i] : [:post, i - p.required.size])

          # Whether the parameter at `slot` (`[kind, index]`) owns the name
          # `name`: it is the first parameter of that name, in ruby's order.
          def owns?(p, name, slot)
            return true unless name.is_a?(Symbol)

            owners = @owners[p] ||= begin
              slots = [*p.required.each_index.map { |i| [[:req, i], p.required[i]] },
                       *p.optional.each_index.map { |i| [[:opt, i], p.optional[i][0]] },
                       [[:rest, 0], p.rest], *p.post.each_index.map { |i| [[:post, i], p.post[i]] },
                       *p.keywords.each_index.map { |i| [[:key, i], p.keywords[i][0]] }, [[:kwrest, 0], p.kwrest], [[:block, 0], p.block]]
              slots.reverse.to_h { |at, owner| [owner, at] }
            end
            owners[name] == slot
          end

          # The code that raises for a required keyword that the call did not
          # give, then for one that the parameters do not take. `kwhash` is
          # nil when the call gave no keywords.
          #: (Hir::Params p) -> ^(Integer?) -> void
          def keywords_check(p)
            required = p.required_keywords
            required_table = id_table(required) + 8
            ids = p.keywords.map(&:first)
            ids_table = id_table(ids) + 8
            kwrest = p.kwrest
            lambda do |kwhash|
              hash = kwhash || @qnil
              next check(@kern.zr_kw_none(hash)) if kwrest == :nokey

              check(@kern.zr_kw_missing(hash == @qnil ? @kern.zr_hash_new : hash, required_table, required.size)) unless required.empty?
              check(@kern.zr_kw_unknown(hash, ids_table, ids.size)) if kwrest.nil? && hash != @qnil
            end
          end

          # Two values. The first is the code that binds each keyword to its
          # value in the keywords Hash (nil when the call gave none), to a
          # default that is ready (`Hir::Params.ready?`), or to nil, and that
          # returns the names of the absent ones. The second has the code of
          # each other default, by its name.
          #: (Hir::Params p, Scope s) -> [^(Frame, Integer?, Integer) -> Array[Symbol], Array[[Symbol, ^(Frame) -> void]]]
          def keywords_binder(p, s)
            ids_table = id_table(p.keywords.map(&:first)) + 8
            stores = p.keywords.each_with_index.map do |(name, default), i|
              store = local_store(name, 0, s) if owns?(p, name, [:key, i])
              ready = code(default, s) if Hir::Params.ready?(default)
              [name, id(name), store, ready] #: [Symbol, Integer, (^(Frame, Integer) -> void)?, (^(Frame) -> Integer)?]
            end
            defaults = p.keywords.filter_map do |name, default|
              next if default.nil? || Hir::Params.ready?(default)

              store = local_store(name, 0, s)
              value = code(default, s)
              [name, ->(f) { store.call(f, value.call(f)) }] #: [Symbol, ^(Frame) -> void]
            end
            kwrest = p.kwrest
            rest = kwrest && owns?(p, kwrest, [:kwrest, 0]) ? local_store(kwrest, 0, s) : nil
            count = stores.size
            bind = lambda do |f, kwhash, mut|
              hash = kwhash || @qnil
              absent = [] #: Array[Symbol]
              stores.each do |name, key, store, ready|
                v = hash == @qnil ? @qundef : @kern.zr_kw_get(hash, key)
                if v == @qundef
                  absent << name
                  v = ready ? ready.call(f) : @qnil
                end
                store&.call(f, v)
              end
              rest&.call(f, hash == @qnil ? @kern.zr_hash_new : check(@kern.zr_kw_rest_mut(hash, ids_table, count, mut)))
              absent
            end
            [bind, defaults]
          end
        end
      end
    end
  end
end
