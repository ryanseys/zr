# The Proc of a Method calls the method with no frame of the program
# around it when a thread, a fiber or an enumerator's fiber starts there.
class C; end

def shown(value)
  value.inspect.gsub(/0x\h+/, "0x")
end

def show(receiver, name, *args)
  body = receiver.method(name)
  runs = {
    thread: -> { Thread.new(*args, &body).value },
    fiber: -> { Fiber.new(&body).resume(*args) },
    enumerator: -> { receiver.enum_for(name, *args).next },
  }
  answers = runs.transform_values do |run|
    shown(run.call)
  rescue Exception => e
    "#{e.class}: #{e.message.lines.first&.chomp}"
  end
  puts "#{name}(#{args.map(&:inspect).join(", ")})"
  answers.each { |how, answer| puts "  #{how}: #{answer}" }
end

Thread.report_on_exception = false

show self, :local_variables
show self, :eval, "1 + 1"
show self, :eval, "x = 1; binding.local_variables"
show self, :eval, "__method__"
show self, :eval, "[self, __FILE__]"
show self, :eval, "Module.nesting"
show self, :instance_eval, "self"
show self, :instance_eval, "binding.receiver"
show self, :send, :local_variables
show self, :send, :eval, "1 + 1"
show self, :autoload, :Zork, "zork"
show self, :autoload?, :Zork
show C, :class_eval, "self"
show C, :class_eval, "def zz = 1"
show C, :class_eval, "binding.receiver"
show C, :class_eval, "Module.nesting"
show C, :instance_eval, "self"
show Kernel, :local_variables
show Kernel, :eval, "1 + 1"
show Kernel, :autoload, :Zork3, "zork"
show method(:local_variables), :call
show method(:eval), :call, "1 + 1"
show binding, :eval, "binding.local_variables"
show binding, :local_variable_get, :zork
show Module, :nesting
show Module, :used_modules
show RubyVM::InstructionSequence, :compile, "1"
show RubyVM::InstructionSequence.compile("1 + 1"), :eval
show self, :require_relative, "no_such_file"
show self, :caller
show self, :caller_locations
show self, :warn
show self, :raise, "a message"
show self, :catch
show self, :__dir__

# Called in a block, it reads the scope around the block.
constants = Module.method(:constants)
class C
  INNER = 1
  p Module.method(:constants).call.include?(:INNER)
  p [1].map { Module.method(:constants).call.include?(:INNER) }
end
p [1].map { constants.call.include?(:INNER) }
# zr-test: needs fibers
