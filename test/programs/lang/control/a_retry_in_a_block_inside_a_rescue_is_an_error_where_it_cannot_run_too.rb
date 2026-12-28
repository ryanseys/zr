# A retry in a block is no retry of the rescue that the block stands in,
# and the parser says so, also where a branch that cannot run holds it.
def read(text)
  eval(text)
  p :ran
rescue SyntaxError => e
  p e.message[/Invalid .*/]
end

read(<<~RUBY)
  begin
    raise "y"
  rescue
    [1].each { retry if false }
  end
RUBY
read("begin; raise; rescue; [1].each { retry }; end")
read("[1].each { retry if false }")
read("tries = 0; begin; tries += 1; raise if tries < 3; rescue; retry; end; p tries")
read("tries = 0; begin; [1].each { begin; tries += 1; raise if tries < 3; rescue; retry; end }; end; p tries")
