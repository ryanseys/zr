# frozen_string_literal: true

require "test_helper"
require_relative "../../lib/zr/backend/aarch64"
require_relative "../../lib/zr/backend/x86_64"
require_relative "../../lib/zr/ir/passes"
require_relative "../support/random_ir"
require_relative "../../lib/zr/obj/jit/fiddle"

# Checks the machine code of this host's backend, with registers and
# without, against the interpreter.
#
# `RandomIR` writes the functions from seeds. Each function runs in
# `IR::Interp`, and then through the JIT: with every value allocated, with
# every value in its frame home, and with every value allocated after the
# passes. The results must be the same. A failure prints the seed and the
# function, and `ZR_SEED=` starts from that seed.
class RegallocDifferentialTest < Minitest::Test
  COUNT = Integer(ENV.fetch("ZR_DIFFERENTIAL", 200))
  # What each run makes of the functions, and whether it allocates.
  RUNS = {
    "allocated" => [:itself.to_proc, true],
    "spilled" => [:itself.to_proc, false],
    "allocated after the passes" => [->(f) { Zr::IR::Passes.prepare(f, strict: true) }, true]
  }.freeze

  def setup
    @arch = Zr::Target.host_triple[/\A(?:aarch64|x86_64)/]&.to_sym
    skip "needs an aarch64 or an x86-64 host" unless @arch
  end

  RUNS.each do |name, (change, allocate)|
    define_method("test_code_that_is_#{name.tr(" ", "_")}_matches_the_interpreter") do
      seed = Integer(ENV.fetch("ZR_SEED") { Random.new_seed % (1 << 31) })
      seeds = (seed...(seed + COUNT)).to_a
      plain = Zr::Test::RandomIR.functions(seeds)
      helpers = plain.last(plain.size - COUNT)
      code = loaded(Zr::Test::RandomIR.functions(seeds).map(&change), allocate)
      seeds.each_with_index do |s, n|
        want = Zr::Test::RandomIR.answers([plain[n], *helpers], "main_#{s}")
        assert_equal want, code.call("main_#{s}"), -> { "ZR_SEED=#{s} #{name}\n#{dump(plain[n])}" }
      end
    end
  end

  private

  # The functions loaded into this process: a Proc that gives the answers
  # of one of them. Each call starts from the first contents of the statics.
  def loaded(functions, allocate)
    backend = @arch == :aarch64 ? Zr::Backend::Aarch64 : Zr::Backend::X86_64
    data = Zr::Test::RandomIR.data
    symbols = Zr::Obj::JIT.load(backend.unit(functions, data, allocate: allocate), syscalls: Zr::Obj::JIT::Fiddle.new, arch: @arch)
    types = [*[Fiddle::TYPE_LONG] * 4, Fiddle::TYPE_DOUBLE]
    lambda do |name|
      function = Fiddle::Function.new(symbols.fetch(name), types, Fiddle::TYPE_LONG)
      Zr::Test::RandomIR::ARGS.map do |args|
        data.each { |d| Fiddle::Pointer.new(symbols.fetch(d.name))[0, d.bytes.bytesize] = d.bytes }
        # The interpreter returns the word unsigned, and Fiddle signed.
        function.call(*args) & 0xFFFF_FFFF_FFFF_FFFF
      end
    end
  end

  def dump(f)
    f.blocks.map do |b|
      lines = b.insts.map do |i|
        "    #{i.results.join(", ")}#{" = " unless i.results.empty?}#{i.op}#{".#{i.type}" if i.type}#{".#{i.cond}" if i.cond} " \
          "#{i.args.join(", ")}#{" -> #{i.targets.map { |t, args| "#{t}(#{args.join(", ")})" }.join(" | ")}" if i.targets}" \
          "#{" #{i.callee}" if i.callee}"
      end
      ["  #{b.name}(#{b.params.map { |v, t| "#{v}: #{t}" }.join(", ")}):", *lines].join("\n")
    end.join("\n")
  end
end
