def all(a, (b, c), *e, f, g:, h: 2, **i, &j) = nil
def some(a, b) = yield
def none(*, **nil) = nil
def forward(...) = all(...)
def anonymous(*, **, &) = nil
%i[all some none forward anonymous].each { |name| p RubyVM::InstructionSequence.of(method(name)).to_a[11] }
[proc { |a| }, proc { |a,| }, proc { |a, b| }, proc { _1 }, proc { _2 }, proc { it }, lambda { |a, k: 1| }].each do |code|
  p RubyVM::InstructionSequence.of(code).to_a[11]
end
