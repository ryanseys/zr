p AbstractMethodError.ancestors.take_while { _1 != Object }
shape = Class.new { def area = raise(AbstractMethodError) }
begin
  shape.new.area
rescue ScriptError => e
  p e.class, e.message
end
begin
  raise AbstractMethodError, "no area"
rescue StandardError, AbstractMethodError => e
  p e
end
