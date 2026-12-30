# frozen_string_literal: true

require "rbs"

module Zr
  module Dev
    # The types that Sorbet cannot see in zr's code, as one RBI file for
    # `bin/sorbet`.
    #
    # Sorbet reads the inline RBS of a method, but no .rbs file, no type
    # behind an attribute (`attr_reader :name #: String`) and no Steep note
    # about the class that a module goes into. Each RBS declaration becomes
    # a Ruby one with its type in a `#:` comment, which Sorbet reads:
    #
    #   def self.new: (String name) -> instance
    #   # =>
    #   #: (String name) -> instance
    #   def self.new(name); end
    #
    # What Sorbet has no word for, such as an interface, becomes `untyped`,
    # and a literal type its class. Steep checks both.
    class Signatures
      AST = RBS::AST
      Types = RBS::Types
      UNTYPED = Types::Bases::Any.new(location: nil)
      BOOL = Types::Bases::Bool.new(location: nil)
      # A module whose methods run in another class says so just above or below its first line.
      OWNER = /@(?:type instance|rbs module-self): (\S+)/
      # The names that a parameter cannot have.
      RESERVED = %w[begin class def do else end ensure for if in module next self then unless when while].freeze
      private_constant :AST, :Types, :UNTYPED, :BOOL, :OWNER, :RESERVED

      def initialize
        @out = +"# typed: true\n"
        @scope = []
      end

      def to_s = @out

      # Adds the declarations of a .rbs file, or the inline ones of a .rb file.
      def add(path)
        source = File.read(path)
        buffer = RBS::Buffer.new(name: Pathname(path), content: source)
        if path.end_with?(".rbs")
          RBS::Parser.parse_signature(buffer).last.each { |member| declare(member) }
        else
          @lines = source.lines
          RBS::InlineParser.parse(buffer, Prism.parse(source)).declarations.each { |member| declare_inline(member) }
        end
        self
      end

      private

      def declare(member)
        case member
        when AST::Declarations::Class
          open("class #{member.name}#{" < #{member.super_class.name}" if member.super_class}", member.name) { body(member) }
        when AST::Declarations::Module then open("module #{member.name}", member.name) { body(member) }
        when AST::Declarations::Interface then open("module #{ruby_name(member.name)}", member.name) { body(member) }
        when AST::Declarations::Constant then @out << "#{member.name} = T.unsafe(nil) #: #{type(member.type)}\n"
        # Sorbet wants a method, not a second alias, right after it: hence the empty line.
        when AST::Declarations::TypeAlias then @out << "#: type #{member.name} = #{type(member.type)}\n\n"
        when AST::Members::MethodDefinition then define(member)
        when AST::Members::Attribute then attribute(member, [member.name], singleton: member.kind == :singleton)
        when AST::Members::Include then @out << "include #{member.name}\n" unless member.name.interface?
        when AST::Members::Extend then @out << "extend #{member.name}\n" unless member.name.interface?
        when AST::Members::Alias
          @out << "alias_method #{member.new_name.inspect}, #{member.old_name.inspect}\n" if member.kind == :instance
        end
      end

      # The methods of a .rb file are not repeated: Sorbet reads those itself.
      def declare_inline(member)
        case member
        when AST::Ruby::Declarations::ClassDecl
          open("class #{member.class_name}", member.class_name) { member.members.each { |inner| declare_inline(inner) } }
        when AST::Ruby::Declarations::ModuleDecl
          owner = @lines[[member.node.location.start_line - 2, 0].max, 6].join[OWNER, 1]&.then { |name| ruby_name(name) }
          @out << "# @requires_ancestor: #{owner}\n" if owner
          open("module #{member.module_name}", member.module_name) do
            # Every object that a module goes into has the methods of Kernel.
            @out << "include ::Kernel\n"
            member.members.each { |inner| declare_inline(inner) }
          end
        when AST::Ruby::Members::AttributeMember then attribute(member, member.names) if member.type
        end
      end

      # A module cannot have the name of an interface: `_Moving` is
      # `Interface_Moving`. A module that needs it as its owner has its methods.
      def ruby_name(name) = name.to_s.sub(/(?<=\A|::)_/, "Interface_")

      def open(line, name)
        @out << line << "\n"
        @scope.push(name.to_s)
        yield
        @scope.pop
        @out << "end\n"
      end

      def body(declaration)
        params = declaration.type_params
        @out << "extend T::Generic\n" if params.any?
        params.each { |param| @out << "#{param.name} = type_member\n" }
        declaration.members.each { |member| declare(member) }
      end

      # `attr_reader` from AttrReader or AttrReaderMember.
      def attribute(member, names, singleton: false)
        kind = member.class.name[/Attr(Reader|Writer|Accessor)/, 1].downcase
        @out << "class << self\n" if singleton
        names.each { |name| @out << "#: #{type(member.type)}\nattr_#{kind} :#{name}\n" }
        @out << "end\n" if singleton
      end

      def define(member)
        types = member.overloads.map(&:method_type)
        return if types.any? { |type| type.type.is_a?(Types::UntypedFunction) }

        @singleton = member.kind == :singleton
        signature, params = types.one? ? [method_type(types.first), params(types.first)] : overloaded(member.name, types)
        @out << "#: #{signature}\ndef #{member.name}(#{params}); end\n" unless @singleton
        @out << "#: #{signature}\ndef self.#{member.name}(#{params}); end\n" unless member.kind == :instance
      ensure
        @singleton = false
      end

      # Sorbet has no overloads outside its own signatures: one method takes
      # every argument, and has the return type if all of them agree.
      def overloaded(name, types)
        returns = types.map { |type| type(type.type.return_type) }.uniq
        result = returns.one? ? returns.first : "untyped"
        return ["(*untyped) -> #{result}", "*args"] if name.end_with?("=")

        ["(*untyped, **untyped) ?{ (?) -> untyped } -> #{result}", "*args, **options, &block"]
      end

      def params(method)
        function = method.type
        @unnamed = 0
        [
          *function.required_positionals.map { |param| name(param) },
          *function.optional_positionals.map { |param| "#{name(param)} = T.unsafe(nil)" },
          *function.rest_positionals&.then { |param| "*#{name(param)}" },
          *function.trailing_positionals.map { |param| name(param) },
          *function.required_keywords.keys.map { |key| "#{key}:" },
          *function.optional_keywords.keys.map { |key| "#{key}: T.unsafe(nil)" },
          *function.rest_keywords&.then { |param| "**#{name(param)}" },
          *("&block" if method.block),
        ].join(", ")
      end

      def name(param)
        name = param.name.to_s
        name.match?(/\A[a-z_]\w*\z/) && !RESERVED.include?(name) ? name : "unnamed#{@unnamed += 1}"
      end

      def method_type(method) = method.map_type { |type| plain(type) }.to_s.gsub(/\s*\n\s*/, " ")

      def type(type) = plain(type).to_s

      # The type in the words that Sorbet has.
      def plain(type)
        case type
        when Types::Literal then [true, false].include?(type.literal) ? BOOL : instance(type.literal.class.name)
        when Types::Interface then UNTYPED
        # In a class method Sorbet knows `instance`, and elsewhere it does not.
        when Types::Bases::Instance then @singleton ? type : instance(@scope.last)
        when Types::Union
          types = type.types.map { |part| plain(part) }.uniq
          types.one? ? types.first : Types::Union.new(types:, location: nil)
        else type.respond_to?(:map_type) ? type.map_type { |part| plain(part) } : type
        end
      end

      def instance(name) = Types::ClassInstance.new(name: RBS::TypeName.parse(name), args: [], location: nil)
    end
  end
end
