# A `return` that ends a file, or that finds nothing to end: each source is
# a file of its own, which prints `after` when it runs to its end.
SOURCES = {
  block: "[1].each { return }",
  eval: "eval('return')",
  block_in_an_eval: "eval('[1].each { return }')",
  proc_from_an_eval: "eval('proc { return }').call",
  eval_in_a_block: "1.times { eval('return') }",
  class_body: "class InClass; [1].each { return }; end",
  module_body: "module InModule; [1].each { return }; end",
  nested_class_body: "class InClass; class Inner; [1].each { return }; end; end",
  singleton_class_body: "class << self; [1].each { return }; end",
  eval_in_a_class_body: "class InClass; eval('return'); end",
  eval_in_a_singleton_class_body: "class << self; eval('return'); end",
  class_body_in_an_eval: "eval('class InClass; [1].each { return }; end')",
  class_new: "Class.new { return }",
  class_eval_of_a_block: "Object.class_eval { return }",
  class_eval_of_a_string: "Object.class_eval('return')",
  instance_eval_of_a_string: "Object.new.instance_eval('[1].each { return }')",
  binding_eval: "1.times { binding.eval('return') }",
  ensures: "begin; eval('return'); ensure; puts 'ensure'; end",
  ensure_in_a_class_body: "class InClass; begin; [1].each { return }; ensure; puts 'ensure'; end; end",
  lambda: "p(-> { [1].each { return 5 }; 6 }.call)",
  lambda_with_an_eval: "p(-> { 1.times { eval('return 5') }; 6 }.call)",
  lambda_with_a_class_body: "p(-> { class InClass; [1].each { return 5 }; end; 6 }.call)",
  lambda_with_a_singleton_class_body: "p(-> { class << self; [1].each { return 5 }; end; 6 }.call)",
  lambda_with_a_class_body_in_an_eval: "p(-> { eval('class InClass; [1].each { return 5 }; end'); 6 }.call)",
  lambda_with_a_proc: "p(-> { proc { return 5 }.call; 6 }.call)",
  lambda_in_a_class_body: "class InClass; p(-> { [1].each { return 5 }; 6 }.call); end",
  proc_with_a_class_body: "proc { class InClass; [1].each { return }; end }.call",
  proc_that_a_lambda_calls: "->(given) { given.call }.call(proc { return })",
  proc_that_a_block_calls: "given = proc { return }; [1].each { given.call }",
  proc_that_an_eval_calls: "given = proc { return }; eval('given.call')",
  proc_that_an_eval_in_a_block_calls: "given = proc { return }; 1.times { eval('given.call') }",
  proc_that_a_method_from_a_block_calls: "given = proc { return }; Object.define_method(:made) { given.call }; made",
  default_of_a_lambda: "p(->(a = (class << self; [1].each { return 5 }; end; 1)) { 6 }.call)",
  method_from_a_block: "Object.define_method(:made) { return 5 }; p made",
}

SOURCES.each do |name, source|
  puts "#{name}:"
  File.write("#{name}.rb", <<~RUBY)
    begin
      #{source}
    rescue LocalJumpError => e
      p [e.message, e.reason, e.exit_value]
    end
    puts "after"
  RUBY
  load "./#{name}.rb"
end
