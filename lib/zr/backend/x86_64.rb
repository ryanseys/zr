# frozen_string_literal: true

require_relative "x86_64/codegen"
require_relative "x86_64/stub"
require_relative "native/emitter"

module Zr
  module Backend
    # The x86-64 backend, for the System V ABI. `Codegen` writes each
    # function's machine code with its own `Assembler`, and `Stub` holds
    # the functions that the kernel subset cannot express.
    module X86_64
      extend Native::Emitter

      Spelled = Native::Spelled

      # A unit with a second version of each function that has an `ffma`,
      # for the processors with no such instruction: those before 2013, and
      # some later ones. The first version has a test at its start and goes
      # on in the second one (`Codegen#choose_version`).
      # @rbs override
      def self.unit(functions, data, **, &)
        super(functions.flat_map { |f| fused?(f) ? [f, in_software(f)] : [f] }, data, **, &)
      end

      # The name of the version of the function `name` that has no `ffma`.
      #: (String name) -> String
      def self.software(name) = "#{name}_in_software"

      # Whether the function has an `ffma`. The callees tell it for almost
      # every function without a look at the instructions.
      #: (IR::Function | Obj::Code f) -> bool
      def self.fused?(f)
        f.is_a?(IR::Function) && f.callees.any? { |c| c.symbol == IR::Inst::SOFT_FMA } &&
          f.blocks.any? { |b| b.insts.any? { |i| i.op == :ffma } }
      end

      # A copy of `f` that calls the def of each `ffma`.
      #: (IR::Function f) -> IR::Function
      def self.in_software(f)
        copy = Marshal.load(Marshal.dump(f)) #: IR::Function
        copy.name = software(f.name)
        copy.blocks.each { |b| b.insts.each { |i| i.op = :call if i.op == :ffma } }
        copy
      end
    end
  end
end
