# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "bare raise with no active rescue constructs a runtime" do
  # Bare `raise` (re-raise) outside any active `rescue` clause -- real
  # Ruby constructs a fresh `RuntimeError` with an EMPTY message rather
  # than erroring (oracle-verified: `ruby -e 'begin; raise; rescue => e;
  # puts "[#{e.message}]"; end'` -> `"[]"`).

  begin
    raise
  rescue => e
    puts "[#{e.message}]"
  end
end

part "begin rescue used as an expressions value" do
  x = begin
    raise "bad"
  rescue
    -1
  end
  puts x
end

part "case in pattern matching inside a rescue body" do
  # Composes pattern matching with exception handling --
  # `e.send(:message)` is a `Poly` expression, matched via `case/in`'s own
  # `#deconstruct`-independent `ClassCheck`/`Capture` path.

  begin
    raise "boom"
  rescue => e
    case e.send(:message)
    in String => s
      puts "matched string: #{s}"
    end
  end
end

part "dot class works on rescue bindings and poly receivers" do
  begin
    raise "boom"
  rescue => e
    puts e.class
  end

  mixed = [1, "two", nil]
  mixed.each do |v|
    puts v.class
  end
end

part "else clause runs only on the no exception path" do
  begin
    puts "body"
  rescue
    puts "rescued"
  else
    puts "else ran"
  ensure
    puts "ensure ran"
  end
end

part "ensure runs when no exception is raised and there is no" do
  begin
    puts "no exception"
  ensure
    puts "ensure always"
  end
end

part "exception attributes raise when unset and private call" do
  # KeyError#key / #receiver and NameError#receiver raise ArgumentError when
  # never set, but a real miss (nil.foo, h.fetch) sets them. NoMethodError's
  # 4th positional is the private_call? flag.

  p((begin; KeyError.new("m").key; rescue => e; e.class; end))
  p((begin; KeyError.new("m").receiver; rescue => e; e.class; end))
  p((begin; NoMethodError.new("m").receiver; rescue => e; e.class; end))
  p((begin; NameError.new("m", :n).receiver; rescue => e; e.class; end))
  p((begin; KeyError.new("m", key: :k, receiver: {}).key; rescue => e; e.class; end))
  p((begin; nil.foo; rescue => e; e.receiver; end))
  h = { a: 1 }
  p((begin; h.fetch(:z); rescue => e; e.key; end))
  p NoMethodError.new("m", :nm, [1], true).private_call?
  p NoMethodError.new("m", :nm, [1]).private_call?
  p NoMethodError.new("m", :nm, [1, 2]).args
end

part "exception equality exception method and message coercion" do
  e = RuntimeError.new("m")
  e2 = RuntimeError.new("m")
  p e == e2
  p e == RuntimeError.new("other")
  p e == "not an exception"
  p e.eql?(e)
  p e.eql?(e2)
  p e.exception.equal?(e)
  p e.exception("n").message
  p e.exception("n").equal?(e)
  p RuntimeError.exception("z").message
  p RuntimeError.exception("z").class
  p RuntimeError.new(42).message
  p RuntimeError.new(:sym).message
  p ArgumentError.new([1, 2]).message
  p [true, false].include?(Exception.to_tty?)
end

part "native exception hides its message ivar" do
  # A raised native exception exposes NO `@message` ivar (CRuby stores it in a
  # hidden slot): `instance_variables` is empty and `@message` reads nil.

  begin
    raise ArgumentError, "boom"
  rescue => e
    p e.instance_variables
    p e.instance_variable_get(:@message)
    puts e.message
  end
end

part "nested begin ensure runs inner before outer" do
  begin
    begin
      puts "inner body"
    ensure
      puts "inner ensure"
    end
  ensure
    puts "outer ensure"
  end
end

part "nomethod receiver parens" do
  r001 = (begin; ({a: 1}).nope; rescue NoMethodError => e001; e001.receiver; end); p r001

  p(begin; ({}).nope; rescue NoMethodError => e; e.receiver; end)
  # => {}
  p(begin; ({"x" => 1}).nope; rescue NoMethodError => e; e.receiver; end)
  # => {"x" => 1}
  p(begin; ({a: 1}).nope; rescue NoMethodError => e; e.receiver.class; end)
  # => Hash

  h = {a: 1}
  p(begin; h.nope; rescue NoMethodError => e; e.receiver; end)      # => {a: 1}
  p(begin; ({a: 1}).nope; rescue NoMethodError => e; e.name; end)   # => :nope
  p(begin; ({a: 1}).nope; rescue NoMethodError => e; e.message; end)
  #   => "undefined method 'nope' for an instance of Hash"
  p(begin; [1].nope; rescue NoMethodError => e; e.receiver; end)    # => [1]
  p(begin; :s.nope; rescue NoMethodError => e; e.receiver; end)     # => :s
end

part "pattern naming an undefined constant raises name error" do
  x = 5
  r = begin
    case x
    in NopeClass then "a"
    else "b"
    end
  rescue => e
    "#{e.class}: #{e.message}"
  end
  puts r
end

part "poly receiver call with unknown keyword raises at runtime" do
  # The other old silent-drop site: kwargs on a Poly receiver now ride
  # the G2 convention; an undefined method stays a real NoMethodError.

  begin
    raise "boom"
  rescue => e
    begin
      e.foo(bar: 1)
    rescue NoMethodError
      puts "no method, kwargs carried"
    end
  end
end
