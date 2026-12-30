# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "constant is how ruby spells a module alias" do
  # Ruby has no separate alias form for a class or module: naming one twice IS
  # assigning its value to a second constant, and the second name then works
  # everywhere the first does -- `include`, a superclass clause, `.new`. oauth2
  # keeps `OAuth2::FilteredAttributes = OAuth2::AUTH_SANITIZER::FilteredAttributes`
  # as a permanent public alias after moving the implementation to another gem;
  # celluloid-io writes `Constants = ::Socket::Constants` and includes that.

  module Vendor
    module Sanitizer
      module FilteredAttributes
        def filtered = :filtered
      end

      class Base
        def kind = :base
      end
    end
  end

  module App
    # The alias sits in the ENCLOSING scope, and the class body one level in
    # reads it -- ruby's lexical lookup. A search that ignores scope would
    # find the wrong module here.
    FilteredAttributes = Vendor::Sanitizer::FilteredAttributes

    class Authenticator
      include FilteredAttributes
    end

    # ... and as a superclass, anchored at the top level with `::`.
    Base = ::Vendor::Sanitizer::Base
    class Client < Base
      def kind = [:client, super]
    end
  end

  p App::Authenticator.new.filtered
  p App::Client.new.kind
  p App::Authenticator.ancestors.include?(Vendor::Sanitizer::FilteredAttributes)
  p App::Client.superclass.equal?(Vendor::Sanitizer::Base)

  # An alias OF an alias resolves through.
  module Deeper
    Same = App::Base
    class Grand < Same
    end
  end
  p Deeper::Grand.superclass.equal?(Vendor::Sanitizer::Base)
end

part "module const defined" do
  class A
    X = 1
    Y = "two"
  end

  puts A.const_defined?(:X)
  puts A.const_defined?(:Y)
  puts A.const_defined?(:Z)

  class B
  end

  puts B.const_defined?(:W)
end

part "module const get and const defined reflect the registry" do
  module M
    X = 7
    module N
    end
  end
  puts M.const_get(:X)
  puts M.const_get("X")
  p M.const_defined?(:X)
  p M.const_defined?(:Nope)
  p M.const_defined?(:N)
  p M.const_get(:N).is_a?(Module)
  begin; M.const_get(:Missing); rescue NameError => e; puts e.message; end
  begin; M.const_defined?("bad"); rescue NameError => e; puts e.message; end
end
