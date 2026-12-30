# frozen_string_literal: true

require "test_helper"
require_relative "../../tool/lib/zr/dev/signatures"

# What Sorbet gets of the types that it cannot read: the RBS of sig/ and of
# attributes, as Ruby.
class DevSignaturesTest < Minitest::Test
  def test_a_class_keeps_its_types
    ruby = ruby("a.rbs", <<~RBS)
      class Zr::Row < Struct[untyped]
        attr_reader name: String
        def self.new: (String name, ?size: Integer) -> instance
        def each: () { (Integer) -> void } -> self
      end
    RBS

    assert_equal <<~RUBY, ruby
      # typed: true
      class Zr::Row < Struct
      #: String
      attr_reader :name
      #: (String name, ?size: Integer) -> instance
      def self.new(name, size: T.unsafe(nil)); end
      #: () { (Integer) -> void } -> self
      def each(&block); end
      end
    RUBY
  end

  def test_overloads_take_every_argument
    ruby = ruby("a.rbs", "module Zr\n  def at: (Integer) -> String | (String) -> String\nend\n")

    assert_includes ruby, "#: (*untyped, **untyped) ?{ (?) -> untyped } -> String\ndef at(*args, **options, &block); end\n"
  end

  def test_types_that_sorbet_has_no_word_for_are_wider
    ruby = ruby("a.rbs", "module Zr\n  interface _Sink\n  end\n  type mode = :raw | :json\n  def put: (_Sink) -> true\nend\n")

    assert_includes ruby, "#: type mode = Symbol\n"
    assert_includes ruby, "#: (untyped) -> bool\ndef put(unnamed1); end\n"
  end

  def test_the_attributes_and_the_owner_of_an_inline_module
    ruby = ruby("a.rb", <<~RUBY)
      module Zr
        # @rbs module-self: Function
        module Sends
          attr_accessor :op #: Symbol

          def send = nil
        end
      end
    RUBY

    assert_includes ruby, "# @requires_ancestor: Function\nmodule Sends\n"
    assert_includes ruby, "#: Symbol\nattr_accessor :op\n"
    refute_includes ruby, "def "
  end

  private

  def ruby(name, source)
    Dir.mktmpdir do |dir|
      File.write(path = File.join(dir, name), source)
      Zr::Dev::Signatures.new.add(path).to_s
    end
  end
end
