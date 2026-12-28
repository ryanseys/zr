# frozen_string_literal: true

# Derived from the C of CRuby and of its gems (Ruby or BSD-2-Clause); see
# THIRD_PARTY_NOTICES.md.
#
# The checks and conversions of the arguments of the eval forms that take
# a string, as eval.c makes them. The forms of both back ends share them
# (forms.rb, interpreter_forms.rb). The primitives that read the calling
# frame stay in each form: here they would read this module's frame.
# Each method is hidden, so an error's backtrace starts at the form, as
# ruby's does.

module Zr
  class Eval
    module Arguments
      # `binding`, eval's second argument, which must be a Binding.
      def self.binding!(binding)
        Primitive.attr! :hidden
        return binding if binding.is_a?(Binding)

        raise TypeError, "wrong argument type #{conversion_name(binding)} (expected binding)"
      end

      # rb_f_eval's arguments after the binding: the source and the file as
      # Strings, and the line as a C int. `plain` is true where no file is
      # given, and an explicit nil is a TypeError.
      def self.program(source, file, plain, line)
        Primitive.attr! :hidden
        source = Primitive.zr_str_operand(source)
        file = named(Primitive.zr_str_operand(file)) unless plain
        [source, file, line.equal?(1) ? 1 : Integer.__send__(:int_operand, line)]
      end

      # A file name goes to the parser as a C string (StringValueCStr).
      def self.named(file)
        Primitive.attr! :hidden
        return file unless file.b.include?("\0")

        unit = file.encoding.dummy? || file.encoding.ascii_compatible? ? "\0".b : "\0".encode(file.encoding).b
        step = unit.bytesize
        at = file.b.byteindex(unit)
        at = file.b.byteindex(unit, at + 1) while at && at % step != 0
        raise ArgumentError, "string contains null #{step == 1 ? "byte" : "char"}" if at

        # A name in a wide encoding is its bytes from here.
        file.b
      end

      # eval_under's arguments, for class_eval and instance_eval with no
      # block: 1 to 3 of them, the source and the file as Strings, and the
      # line as a C int. Returns `[source, file, line]`, with nil for a
      # file that is not given and 1 for a line.
      def self.under(args)
        Primitive.attr! :hidden
        raise ArgumentError, wrong_arity(args.size, 1..3) unless (1..3).cover?(args.size)

        source, file, line = args
        source = Primitive.zr_str_operand(source)
        line = args.size > 2 ? Integer.__send__(:int_operand, line) : 1
        [source, file.nil? ? nil : named(Primitive.zr_str_operand(file)), line]
      end
    end
  end
end
