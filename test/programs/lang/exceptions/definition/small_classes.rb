# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a method body rescue needs no begin of its own" do
  class Worker
    def safe
      raise "oops"
    rescue => e
      "handled: #{e.send(:message)}"
    end
  end
  puts Worker.new.safe
end

part "a rescue modifier supplies the value where the expression" do
  class Unsafe
    def op(n)
      raise "negative" if n < 0
      n * 2
    end
  end
  class Calc
    def safe_op(n) = Unsafe.new.op(n) rescue -1
  end
  c = Calc.new
  puts c.safe_op(5)
  puts c.safe_op(-5)
end

part "a retry runs the body again and the ensure sees how many" do
  class Attempt
    def initialize
      @attempts = 0
    end

    def attempts
      @attempts
    end

    def run
      begin
        @attempts += 1
        raise "fail" if @attempts < 3
        puts "succeeded after #{@attempts} attempts"
      rescue
        retry if @attempts < 3
      ensure
        puts "ensure ran, attempts=#{@attempts}"
      end
    end
  end
  Attempt.new.run
end

part "an assignment takes the value of a rescue modifier when" do
  class TopRisk
    def risky_top
      raise "bad"
    end
  end
  x = TopRisk.new.risky_top rescue "fallback"
  puts x
end

part "missing method via send raises a rescuable no method" do
  class Plain
    def real
      :real
    end
  end
  p1 = Plain.new
  begin
    p1.send(:nope)
  rescue NoMethodError => e
    puts "caught nope"
  end
  begin
    p1.send(:nope2)
  rescue NameError => e
    puts "caught via NameError"
  end
end
