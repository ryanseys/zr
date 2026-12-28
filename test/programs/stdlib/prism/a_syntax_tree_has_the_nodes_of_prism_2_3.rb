require "prism"
p Prism::VERSION
source = Prism.parse("x = 1\n__END__\nrest")
p source.source.checksum == Prism.parse("x = 1\n__END__\nother").source.checksum, source.data_loc.slice
p Prism.parse("1e-400").warnings.map { [_1.type, _1.message, _1.location.slice] }
p Prism.parse("/[/").errors.map { [_1.type, _1.message] }
p Prism.parse("%r\r\na\r\n").value.statements.body.first.class
p Prism.parse("f(**{}, **nil)").value.statements.body.first.arguments.arguments.first.elements.map(&:class)
begin
  Prism.parse("1", filepath: 1)
rescue => e
  p e.class, e.message
end
begin
  Prism.parse("1", encoding: "none-such")
rescue => e
  p e.class, e.message
end
