# The code of an InstructionSequence is as a file that `eval` runs: a
# `return` ends that code, and the program goes on.
def run(source) = RubyVM::InstructionSequence.compile(source).eval

p run("return; 6")
p run("[1].each { return 5 }; 6")
p run('eval("return 5"); 6')
p run('eval("[1].each { return 5 }"); 6')
p run("begin; return; ensure; puts :ensure; end; 6")
def m = [run("return; 6"), 7]
p m
def lambdas = -> { [run("return; 6"), 8] }.call
p lambdas
begin
  run("class IQ; [1].each { return 5 }; end; 6")
rescue LocalJumpError => e
  p e.message
end
begin
  run("proc { return 5 }").call
rescue LocalJumpError => e
  p e.message, e.reason, e.exit_value
end
p run("->(a) { return a; 9 }").call(4)
puts :end
# zr-test: needs macos linux
