# A `return` in a method, through evals, blocks, class bodies and Bindings:
# each method below returns 5 from the place that its name tells. `:no` is
# the answer when the return left less than the method.
class Returns
  def block_in_an_eval
    eval("[1].each { return 5 }")
    :no
  end

  def proc_from_an_eval
    eval("proc { return 5 }").call
    :no
  end

  def eval_in_an_eval
    eval(%q(eval("return 5"); :no))
    :no
  end

  def block_in_an_eval_in_an_eval
    eval(%q(eval("[1].each { return 5 }"); :no))
    :no
  end

  def eval_in_a_block
    [1].each { eval("return 5") }
    :no
  end

  def eval_in_a_loop
    loop { eval("loop { return 5 }") }
    :no
  end

  def eval_in_a_while
    while true
      eval("[1].each { return 5 }")
      break
    end
    :no
  end

  def singleton_class_body
    class << self
      return 5
    end
    :no
  end

  def block_in_a_singleton_class_body
    class << self
      [1].each { return 5 }
    end
    :no
  end

  def singleton_class_body_in_blocks
    [1].each do
      2.times do
        class << self
          [1].each { return 5 }
        end
      end
    end
    :no
  end

  def eval_in_a_singleton_class_body
    class << self
      eval("return 5")
    end
    :no
  end

  def singleton_class_body_in_an_eval
    eval("class << self; [1].each { return 5 }; end")
    :no
  end

  def class_body_in_an_eval
    eval("class InEval; [1].each { return 5 }; end")
    :no
  end

  def eval_in_a_class_body_in_an_eval
    eval(%q(class InEval; eval("return 5"); end))
    :no
  end

  def class_eval_of_a_string
    Object.class_eval("[1].each { return 5 }")
    :no
  end

  def instance_eval_of_a_string
    Object.new.instance_eval("[1].each { return 5 }")
    :no
  end

  def binding_eval
    binding.eval("[1].each { return 5 }")
    :no
  end

  def binding_of_an_ended_block
    b = [1].map { binding }[0]
    b.eval("return 5")
    :no
  end

  def binding_of_an_ended_eval
    b = eval("[1].map { binding }[0]")
    b.eval("return 5")
    :no
  end

  def binding_of_a_proc
    proc {}.binding.eval("return 5")
    :no
  end

  def inner_of_binding(b)
    b.eval("return 5")
    :inner
  end

  def binding_in_a_method_that_it_called
    inner_of_binding(binding)
    :no
  end

  def recursive_binding(n = 3, b = nil)
    n == 0 ? b.eval("[1].each { return 5 }") : recursive_binding(n - 1, b || binding)
    n
  end

  def lambda_in_an_eval
    [eval("-> { [1].each { return 5 }; :no }").call, 5].uniq.first
  end

  def block_given_in_an_eval
    eval("give { return 5 }")
    :no
  end

  def give
    yield
    :given
  end

  def sort_block_in_an_eval
    eval("[2, 1].sort { return 5 }")
    :no
  end

  def proc_of_an_ended_lambda
    made = eval("-> { proc { return 5 } }.call")
    made.call
    :no
  end

  def eval_through_a_method_object
    method(:eval).call("return 5")
    :no
  end

  def eval_through_send
    send(:eval, "[1].each { return 5 }")
    :no
  end

  def class_eval_through_send
    Object.public_send("class_eval", "return 5")
    :no
  end

  def argument_of_a_call
    [1, eval("return 5"), 2]
    :no
  end

  def part_of_a_string
    "a#{eval("return 5")}b"
    :no
  end

  def default_of_a_parameter(_a = eval("return 5"))
    :no
  end

  def body_of_a_rescue
    raise "x"
  rescue
    eval("[1].each { return 5 }")
    :no
  end

  def with_ensures
    begin
      eval(%q(begin; [1].each { return 5 }; ensure; puts "  inner ensure"; end))
    ensure
      puts "  outer ensure"
    end
    :no
  end

  def ensure_that_returns
    return 4
  ensure
    eval("return 5")
  end

  define_method(:method_from_a_block) do
    eval("[1].each { return 5 }")
    :no
  end

  define_method(:method_from_a_block_with_a_class) do
    eval("class InEval; [1].each { return 5 }; end")
    :no
  end
end

def report(name)
  puts "#{name}: #{yield.inspect}"
rescue LocalJumpError => e
  puts "#{name}: #{e.message}, #{e.reason} #{e.exit_value.inspect}"
end

names = Returns.instance_methods(false) - %i[give inner_of_binding]
names.sort_by! { |name| Returns.instance_method(name).source_location.last }
names.each { |name| report(name) { Returns.new.public_send(name) } }

# With no method left to end, the return raises.
def ended_binding = binding
def ended_proc = eval("proc { return 5 }")

report(:ended_binding) { ended_binding.eval("return 5") }
report(:ended_binding_block) { ended_binding.eval("[1].each { return 5 }") }
report(:ended_proc) { ended_proc.call }
