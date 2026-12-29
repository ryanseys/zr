# frozen_string_literal: true

require "zlib"

module Zr
  module Test
    # `ZR_TEST_SHARD=I/N` runs one Nth of the tests: each example whose
    # CRC-32 of "Class#method" is I - 1 modulo N. CI runs the N shards on
    # N machines (.github/workflows/ci.yml, `full`). The hash of each name
    # gives the same split on every machine and keeps the shards about
    # even. The big examples (a class's `big?`, as ForkPool reads it) are all
    # in the first shard: they compile the same library files, such as
    # prism's and rdoc's, and the first one leaves them in that machine's
    # cache for the others. Not on wasm: there most of a big example's time
    # is wasmtime's compile of the whole module, which no other example
    # shares, and one shard with all of them took 70 minutes. The program
    # tier asks the same filter, so a shard builds only its own programs
    # (test/programs_test.rb).
    module Shard
      module_function

      # `[index, count]` from `spec` ("2/4"), or nil without one.
      #: (String? spec) -> [Integer, Integer]?
      def parse(spec)
        return nil if spec.nil? || spec.empty?

        index, count = spec.match(%r{\A(\d+)/(\d+)\z})&.captures&.map(&:to_i)
        unless index && count && count.positive? && index.between?(1, count)
          raise ArgumentError, "ZR_TEST_SHARD is #{spec.inspect}. Set it to I/N with 1 <= I <= N, for example ZR_TEST_SHARD=2/4."
        end

        [index, count]
      end

      # Whether the example `name` of `klass` is in shard `index` of `count`.
      #: (String klass, String name, Integer index, Integer count, ?big: bool) -> bool
      def mine?(klass, name, index, count, big: false)
        (big ? 0 : Zlib.crc32("#{klass}##{name}") % count) == index - 1
      end

      # Keeps only this shard's examples in minitest's filter.
      module Filter
        def filter_runnable_methods(options = {})
          index, count = Shard.parse(ENV.fetch("ZR_TEST_SHARD", nil))
          return super unless count

          together = respond_to?(:big?) && !ENV.fetch("ZR_TARGET", "").start_with?("wasm")
          super.select { |name| Shard.mine?(to_s, name, index, count, big: together && big?(name)) }
        end
      end
    end
  end
end

Minitest::Runnable.singleton_class.prepend(Zr::Test::Shard::Filter)
