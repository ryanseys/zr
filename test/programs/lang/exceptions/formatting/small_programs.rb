# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "exception cause ensure reraise" do
  r001 = (begin
    begin
      raise ArgumentError, "orig"
    ensure
      raise TypeError, "in-ensure"
    end
  rescue => e001
    [e001.class.to_s, e001.cause.class.to_s]
  end); p r001

  r002 = (begin
    begin
      begin; raise ArgumentError, "a"; rescue; raise TypeError, "b"; end
    rescue
      raise
    end
  rescue => e002
    [e002.class.to_s, e002.cause.class.to_s]
  end); p r002
  r3 = (begin; begin; raise "x"; rescue => e; raise ArgumentError, "y"; end; rescue => f; [f.class.to_s, f.cause.class.to_s]; end); p r3
  r4 = (begin; raise "z"; rescue => g; g.cause.inspect; end); p r4
end

part "exception empty message" do
  r001 = (begin; raise; rescue RuntimeError => e001; [e001.class.to_s, e001.message]; end); p r001
  p RuntimeError.new.message
  r2 = (begin; raise "x"; rescue => e; e.message; end); p r2
  r3 = (begin; raise RuntimeError; rescue => e; e.message; end); p r3
  r4 = (begin; raise ArgumentError, ""; rescue => e; e.message; end); p r4
end

part "rescue operand validation" do
  r001 = (begin; begin; raise "x"; rescue 5; :matched; end; rescue TypeError => e001; e001.class.to_s; end); p r001
  empty002 = []
  r002 = (begin; begin; raise ArgumentError, "a"; rescue *empty002; :matched; end; rescue ArgumentError => e002; e002.message; end); p r002
  lst = [ArgumentError, TypeError]
  r1 = (begin; raise TypeError, "t"; rescue *lst => e; e.class.to_s; end); p r1
  r2 = (begin; raise "x"; rescue *lst; :m; rescue => e; e.class.to_s; end); p r2
  r3 = (begin; raise ArgumentError, "a"; rescue *[]; :m; rescue => e; e.message; end); p r3
end
