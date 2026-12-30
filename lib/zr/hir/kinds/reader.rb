# frozen_string_literal: true

require_relative "core_calls"

module Zr
  module Hir
    class Kinds
      # Reads a unit's tree: makes the places, the ways between them, and
      # the operations on them.
      class Reader
        # @rbs @hints: Hints
        # @rbs @scopes: Array[Hash[Symbol, Place]]
        # @rbs @names: Hash[Symbol, Place]
        # @rbs @fields: Hash[Symbol?, Hash[Symbol, Place]]
        # @rbs @results: Hash[Symbol, Place]
        # @rbs @arguments: Hash[Symbol, Hash[Integer | Symbol, Place]]
        # @rbs @method: Symbol
        # @rbs @result: Place
        # @rbs @class: Symbol?
        # @rbs @above: Hash[Symbol, Symbol]
        # @rbs @members: Hash[Symbol, Array[Symbol]]
        # @rbs @initializers: Hash[Symbol, bool]
        # @rbs @mixed: Array[[Symbol, Symbol]]
        # @rbs @made: Array[[Symbol, Array[value], Hash[Symbol, value]]]
        # @rbs @foreign: Array[[Symbol, Operation, value]]
        # @rbs @started: Array[Place]

        include CoreCalls

        # The operators whose result has the kinds that an Operation gives.
        ARITHMETIC = %i[+ - * / % ** modulo quo divmod remainder pow].freeze #: Array[Symbol]
        COMPARISONS = %i[< <= > >= == !=].freeze #: Array[Symbol]
        # The functions of Math that a site calls itself, with the number of
        # their arguments (`Lower::Function::Sends::MATH_DOMAINS`).
        MATH = {
          sqrt: 1, cbrt: 1, sin: 1, cos: 1, tan: 1, asin: 1, acos: 1, atan: 1, atan2: 2, sinh: 1, cosh: 1, tanh: 1,
          asinh: 1, acosh: 1, atanh: 1, exp: 1, expm1: 1, log: 1, log2: 1, log10: 1, log1p: 1, hypot: 2, erf: 1, erfc: 1, gamma: 1
        }.freeze #: Hash[Symbol, Integer]
        # The most classes in one line of superclasses, which ends a loop
        # of names.
        LINE = 32

        # The operands of each operator, by its node.
        attr_reader :operands #: Hash[Node, [value, value]]
        # The locals of each def and block, by its node.
        attr_reader :owned #: Hash[Node, Hash[Symbol, Place]]

        #: (Hints hints) -> void
        def initialize(hints)
          @hints = hints
          @operands = {} #: Hash[Node, [value, value]]
          @operands.compare_by_identity
          @owned = {} #: Hash[Node, Hash[Symbol, Place]]
          @owned.compare_by_identity
          @scopes = [{}]
          @names = {}
          @fields = {}
          @results = {}
          @arguments = {}
          @method = :toplevel
          @result = Place.new
          @class = nil
          @above = {}
          @members = {}
          @initializers = {}
          @mixed = []
          @made = []
          @foreign = []
          @started = []
        end

        # Reads the whole tree, and settles the kinds of its places.
        #: (Hir::node? body) -> void
        def read_all(body)
          read(body)
          connect_mixins
          connect_makers
          Kinds.settle(@started)
          connect_operators
          Kinds.settle(@started)
        end

        private

        #: (untyped node) -> value
        def read(node)
          case node
          when nil then nil
          when Literal then literal(node.value)
          when Local then local(node.name, node.depth)
          when Assign then store(read(node.value), local(node.name, node.depth))
          when IvarRead then field(@class, node.name)
          when IvarWrite then flow(read(node.value), field(@class, node.name))
          when GvarRead, CvarRead then named(node.name)
          when GvarWrite, CvarWrite then flow(read(node.value), named(node.name))
          when ConstRead then constant(node)
          when ConstWrite, ConstOrWrite then constant_write(node)
          when Send then call(node)
          when Seq then last(node.stmts)
          when If
            read(node.cond)
            either(read(node.yes), read(node.no))
          when And, Or then either(read(node.left), read(node.right))
          when Case then case_value(node)
          when Begin then begin_value(node)
          when Return, Next then leave(node.value)
          when Yield then yielded(node)
          when Super then superclass_call(node)
          when ArrayLit then holding(node.elements)
          when LiteralSend then literal_send(node)
          when HashLit then holding(node.pairs.each_slice(2).map { |key, value| read(key) && value })
          when RangeLit then holding([node.low, node.high])
          when Lambda then method_body(:call, node.block)
          when Def then method_body(node.name, node)
          when Block then block_result(node, [])
          when ClassDef then class_body(node)
          when ModuleDef then own_scope(node.name) { read(node.body) }
          when SingletonClassDef then own_scope(@class) { children(node) }
          when MultiAssign then multi_assign(node)
          when IndexOpAssign, AttrOpAssign then op_assign(node)
          else children(node)
          end
        end

        #: (untyped node) -> nil
        def children(node) = Hir.each_child(node) { |child| read(child) }

        #: (Array[untyped] nodes) -> value
        def last(nodes)
          value = nil #: value
          nodes.each { |node| value = read(node) }
          value
        end

        #: (untyped object) -> Integer?
        def literal(object)
          case object
          when Integer then INTEGER
          when Float then FLOAT
          end
        end

        # `value` goes to `place`.
        #: (value value, Place place) -> Place
        def flow(value, place)
          case value
          when Integer
            started = place.add(value)
            @started << started if started
          when Place then value.feed(place)
          end
          place
        end

        # `value` goes to a local, or to one of the ways to its value.
        #: (value value, Place place) -> Place
        def store(value, place)
          place.made = true if value.is_a?(Place) && value.made
          flow(value, place)
        end

        # Any one of the values.
        #: (*value values) -> value
        def either(*values)
          values.compact!
          values.uniq!
          return values.first if values.size < 2

          place = Place.new
          values.each { |value| store(value, place) }
          place
        end

        # A new Array, Hash or Range that holds the values of `nodes`.
        #: (Array[untyped] nodes) -> Place
        def holding(nodes)
          place = Place.new
          nodes.each { |node| flow(node.is_a?(Splat) ? elements(read(node.value)) : read(node), place.elements) }
          place
        end

        # `max` and `min` give one of the elements.
        #: (LiteralSend node) -> value
        def literal_send(node)
          items, *rest = node.general.stmts.map { |step| read(step) }
          %i[max min].include?(node.name) ? elements(items) : rest.last
        end

        #: (value value) -> Place?
        def elements(value) = value.is_a?(Place) ? value.elements : nil

        # The local `name` of the scope `depth` blocks up. The code of an
        # eval can name a scope that is not in the tree.
        #: (Symbol name, Integer depth) -> Place
        def local(name, depth) = (@scopes[-1 - depth] || @names)[name] ||= Place.new

        # A variable that all the code of the unit reads by one name.
        #: (Symbol name) -> Place
        def named(name) = @names[name] ||= Place.new

        # The instance variable or the struct member `name` of the objects
        # of `klass`. A class has those of the first class above it.
        #: (Symbol? klass, Symbol name) -> Place
        def field(klass, name) = (@fields[line(klass).last] ||= {})[name] ||= Place.new

        # The class `name` and those above it, as far as the unit shows.
        #: (Symbol? name) -> Array[Symbol]
        def line(name)
          classes = [] #: Array[Symbol]
          while name && classes.size < LINE
            classes << name
            name = @above[name]
          end
          classes
        end

        #: (Symbol name) -> Place
        def result_of(name) = @results[name] ||= Place.new

        # What the callers of the methods of `name` give for an argument,
        # by its index or its keyword. The `initialize` of a class goes by
        # the name of the class.
        #: (Symbol name, Integer | Symbol key) -> Place
        def argument(name, key) = (@arguments[name] ||= {})[key] ||= Place.new

        #: (ConstRead node) -> value
        def constant(node)
          return FLOAT if Hints.float_constant?(node)

          scope = node.scope
          read(scope) if scope.is_a?(Node)
          named(node.name)
        end

        #: (ConstWrite | ConstOrWrite node) -> value
        def constant_write(node)
          maker = members_maker(node.name, node.value)
          return flow(read(node.value), named(node.name)) unless maker

          own_scope(node.name) { read(maker.block) }
        end

        #: (Case node) -> value
        def case_value(node)
          read(node.subject)
          results = node.clauses.map do |values, body|
            children(values)
            read(body)
          end
          either(*results, read(node.else_body))
        end

        #: (Begin node) -> value
        def begin_value(node)
          results = [read(node.body), *node.rescues.map { |clause| rescued(clause) }, read(node.else_body)]
          read(node.ensure_body)
          either(*results)
        end

        #: (Rescue clause) -> value
        def rescued(clause)
          children(clause.classes)
          read(clause.body)
        end

        #: (untyped node) -> nil
        def leave(node)
          flow(read(node), @result)
          nil
        end

        # The body of a def, or of a lambda, which any `call` can run.
        #: (Symbol name, Def | Block node) -> nil
        def method_body(name, node)
          read(node.receiver) if node.is_a?(Def)
          klass = @class
          key = name == :initialize && klass ? klass : name
          @initializers[klass] = true if klass && key == klass
          within(node.is_a?(Def) ? [own(node)] : [*@scopes, own(node)], name, result_of(name)) do
            parameters(node.params) { |index| argument(key, index) }
            leave(node.body)
          end
        end

        # A place for each parameter, which gets what the block gives for
        # its index or its keyword.
        #: (Params params) { (Integer | Symbol) -> value } -> void
        def parameters(params)
          (params.required + params.optional.map(&:first)).each_with_index do |name, index|
            name.is_a?(MultiTarget) ? take(name, yield(index)) : flow(yield(index), local(name, 0))
          end
          params.keywords.each { |name, _| flow(yield(name), local(name, 0)) }
          (params.optional + params.keywords).each { |name, default| flow(read(default), local(name, 0)) }
        end

        # What a block literal gives, run with `given`: a value for each of
        # its parameters. Two or more parameters also take a lone Array
        # apart, and the second one gets the value of a Hash's pair.
        #: (Block block, Array[value] given) -> Place
        def block_result(block, given)
          result = Place.new
          within([*@scopes, own(block)], @method, result) do
            apart = elements(given.first) if given.size == 1 && block.params.positional > 1
            parameters(block.params) do |index|
              next unless index.is_a?(Integer)

              apart ? either(apart, (given.first if index == 1)) : given[index]
            end
            leave(block.body)
          end
          result
        end

        # The locals of a def or a block.
        #: (Def | Block node) -> Hash[Symbol, Place]
        def own(node) = @owned[node] ||= {}

        #: (Array[Hash[Symbol, Place]] scopes, Symbol method, Place result) { () -> void } -> nil
        def within(scopes, method, result)
          saved = [@scopes, @method, @result] #: [Array[Hash[Symbol, Place]], Symbol, Place]
          @scopes = scopes
          @method = method
          @result = result
          yield
          @scopes, @method, @result = saved
          nil
        end

        # A class or module body, which sees no local around it.
        #: (Symbol? name) { () -> void } -> nil
        def own_scope(name, &)
          saved = @class
          @class = name
          within([{}], :toplevel, Place.new, &)
          @class = saved
          nil
        end

        #: (ClassDef node) -> nil
        def class_body(node)
          above = node.superclass
          if (maker = members_maker(node.name, above))
            own_scope(node.name) { read(maker.block) }
          else
            read(above)
            @above[node.name] ||= above.name if above.is_a?(ConstRead)
          end
          own_scope(node.name) { read(node.body) }
        end

        # `node`, if it is a call that makes a class with members. Then the
        # class `name` has them, each with its accessors.
        # The values of the symbol literals of `args`.
        #: (Array[node] args) -> Array[Symbol]
        def symbols(args)
          args.filter_map do |arg|
            value = arg.value if arg.is_a?(Literal)
            value if value.is_a?(Symbol)
          end
        end

        #: (Symbol name, untyped node) -> Send?
        def members_maker(name, node)
          return unless node.is_a?(Send) && @hints.members?(node)

          names = symbols(node.args)
          @members[name] = names
          names.each { |member| accessor(member, field(name, member)) }
          node
        end

        # The methods `name` and `name=` that read and write `place`.
        #: (Symbol name, Place place) -> void
        def accessor(name, place)
          place.feed(result_of(name))
          argument(:"#{name}=", 0).feed(place)
        end

        #: (MultiAssign node) -> value
        def multi_assign(node)
          target = node.target
          value = node.value
          return take(target, read(value)) unless value.is_a?(ArrayLit) && target.rest.nil? &&
                                                  target.lefts.size == value.elements.size && value.elements.none?(Splat)

          target.lefts.zip(value.elements.map { |element| read(element) }) { |to, given| assign(to, given) }
          nil
        end

        # The targets take the elements of `value`.
        #: (MultiTarget targets, value value) -> nil
        def take(targets, value)
          each = elements(value)
          [*targets.lefts, *targets.rights].each { |target| assign(target, each) }
          assign(targets.rest, value) if targets.rest.is_a?(Node)
          nil
        end

        # `value` goes to `target`: a variable's node with no value, a send
        # to append the value to, or more targets.
        #: (untyped target, value value) -> void
        def assign(target, value)
          case target
          when Assign then store(value, local(target.name, target.depth))
          when IvarWrite then flow(value, field(@class, target.name))
          when GvarWrite, CvarWrite, ConstWrite then flow(value, named(target.name))
          when MultiTarget then take(target, value)
          when Send
            place = target.name == :[]= ? elements(read(target.recv)) : argument(target.name, 0)
            children(target.args)
            flow(value, place) if place
          end
        end

        # `recv[i] op= value` and `recv.name op= value`.
        #: (IndexOpAssign | AttrOpAssign node) -> value
        def op_assign(node)
          recv = read(node.recv)
          if node.is_a?(IndexOpAssign)
            children(node.args)
            old = new = elements(recv)
          else
            old = result_of(node.name)
            new = argument(:"#{node.name}=", 0)
          end
          value = read(node.value)
          value = operation(node, node.op, old, value) unless %i[or and].include?(node.op)
          flow(value, new) if new
          value
        end

        # The result of `left op right`, which `node` sends.
        #: (Node node, Symbol op, value left, value right) -> value
        def operation(node, op, left, right)
          @operands[node] = [left, right]
          left.read = true if left.is_a?(Place)
          right.read = true if right.is_a?(Place)
          return unless ARITHMETIC.include?(op)

          made = Operation.new(left, right)
          @started << made.result unless made.result.kinds.zero?
          made.result.share(left) if left.is_a?(Place)
          @foreign << [op, made, right] if @hints.known?(op)
          made.result
        end

        # `-recv`, which has the kinds of `recv`.
        #: (Send node, value recv) -> value
        def negation(node, recv)
          @operands[node] = [recv, nil]
          return recv unless recv.is_a?(Place)

          recv.read = true
          made = Operation.new(recv, recv)
          @started << made.result unless made.result.kinds.zero?
          either(made.result, (result_of(:-@) if @hints.known?(:-@)))
        end

        # A function of Math, which a site calls itself (`Sends#math`).
        #: (Array[value] values) -> Place
        def function(values)
          values.each { |value| value.read = true if value.is_a?(Place) }
          place = flow(FLOAT, Place.new)
          place.made = true
          place
        end

        #: (untyped node) -> bool
        def math?(node) = node.is_a?(ConstRead) && node.name == :Math && (node.scope.nil? || node.scope == :top)

        #: (Yield node) -> value
        def yielded(node)
          own = :"yield #{@method}"
          node.args.each_with_index { |arg, index| flow(read(arg), argument(own, index)) }
          read(node.kwargs)
          result_of(own)
        end

        #: (Super node) -> value
        def superclass_call(node)
          values = node.args.map { |arg| read(arg) }
          keywords = keyword_values(node.kwargs)
          read(node.block)
          klass = @class
          if klass && @method == :initialize
            above = @above[klass]
            give_members(klass, values, keywords)
            @made << [above, values, keywords] if above
            return
          end
          pass(@method, values, keywords)
          result_of(@method)
        end

        # The arguments go to the methods of `name`.
        #: (Symbol name, Array[value] values, Hash[Symbol, value] keywords) -> void
        def pass(name, values, keywords)
          values.each_with_index { |value, index| flow(value, argument(name, index)) }
          keywords.each { |key, value| flow(value, argument(name, key)) }
        end

        # The values of the keywords in a call.
        #: (HashLit? pairs) -> Hash[Symbol, value]
        def keyword_values(pairs)
          values = {} #: Hash[Symbol, value]
          pairs&.pairs&.each_slice(2) do |key, value|
            read(key)
            given = read(value)
            name = key.value if key.is_a?(Literal)
            values[name] = given if name.is_a?(Symbol)
          end
          values
        end

        # A call: what the methods of the unit with this name give, and what
        # the core's own gives.
        #: (Send node) -> value
        def call(node)
          name = node.name
          recv = read(node.recv)
          values = node.args.map { |arg| read(arg) }
          keywords = keyword_values(node.kwargs)
          if values.size == 1 && (ARITHMETIC.include?(name) || COMPARISONS.include?(name))
            return operation(node, name, recv, values.first)
          end

          return negation(node, recv) if name == :-@ && values.empty?
          return function(values) if MATH[name] == values.size && math?(node.recv)

          define(node) unless node.recv
          known = @hints.known?(name)
          pass(name, values, keywords) if known
          ran = run(node, recv, values, known)
          return make(node, values, keywords, ran) if name == :new

          either(core_call(name, recv, values, ran), (result_of(name) if known))
        end

        # Runs the block of a call, if it is a literal: its parameters get
        # what the core's method of this name gives them, and what the
        # unit's own yields. The place of its result.
        #: (Send node, value recv, Array[value] values, bool known) -> Place?
        def run(node, recv, values, known)
          block = node.block
          unless block.is_a?(Block)
            read(block)
            return
          end
          carried = Place.new
          given = core_yields(node.name, recv, values, carried)
          own = :"yield #{node.name}"
          given = Array.new([given.size, block.params.positional].max) { |i| either(given[i], argument(own, i)) } if known
          result = block_result(block, given)
          result.feed(carried) if CoreCalls::CARRIED.include?(node.name)
          result.feed(result_of(own)) if known
          result
        end

        # `attr_reader :x` and the like, and `include Name`.
        #: (Send node) -> void
        def define(node)
          klass = @class
          return unless klass

          if Hints::ACCESSORS.key?(node.name)
            symbols(node.args).each { |name| accessor(name, field(klass, :"@#{name}")) }
          elsif %i[include prepend].include?(node.name)
            node.args.each { |arg| @mixed << [klass, arg.name] if arg.is_a?(ConstRead) }
          end
        end

        # A module's methods and those of a class that includes it share the
        # instance variables.
        #: () -> void
        def connect_mixins
          @mixed.each do |klass, mod|
            @fields[mod]&.each do |name, place|
              own = field(klass, name)
              own.feed(place)
              place.feed(own)
            end
          end
        end

        # What `Name.new` gets goes to the first `initialize` in the line of
        # the class, or to the members of the class.
        #: () -> void
        def connect_makers
          @made.each do |name, values, keywords|
            klass = line(name).find { |above| @initializers.key?(above) || @members.key?(above) } or next
            @initializers.key?(klass) ? pass(klass, values, keywords) : give_members(klass, values, keywords)
          end
        end

        #: (Symbol klass, Array[value] values, Hash[Symbol, value] keywords) -> void
        def give_members(klass, values, keywords)
          @members[klass]&.each_with_index do |member, index|
            flow(values[index] || keywords[member], field(klass, member))
          end
        end

        # An operator that the unit defines runs for a receiver that is no
        # number: its argument and its result are the operation's.
        #: () -> void
        def connect_operators
          @foreign.each do |name, operation, right|
            next unless operation.foreign?

            flow(right, argument(name, 0))
            result_of(name).feed(operation.result)
            @started.push(argument(name, 0), result_of(name))
          end
        end
      end
    end
  end
end
