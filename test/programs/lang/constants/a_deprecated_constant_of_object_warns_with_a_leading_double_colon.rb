# rb_const_warn_if_deprecated names a constant of Object `::Name`, and
# one of any other module `Mod::Name` (irb's ::RubyLex warns so).
Warning[:deprecated] = true
module Warning
  def self.warn(message, category: nil, **) = $stdout.print("#{category.inspect} #{message}")
end

Old = 1
Object.deprecate_constant :Old
module Box
  Inner = 2
  deprecate_constant :Inner
  def self.read = Old
end

p Old, ::Old, Object::Old, Object.const_get(:Old), Box.read
p defined?(Old), Box::Inner, Box.const_get(:Inner)
class Object
  p Old
end

# A class or a module body reads the constant that it opens.
module Box
  class Shape; end
  module Tools; end
  class Hidden; end
  deprecate_constant :Shape, :Tools
  private_constant :Hidden
  class Shape; end
  class Hidden; end
end
class Box::Shape; end
module Box::Tools; end
[-> { class Box::Inner; end }, -> { class Box::Hidden; end }, -> { module Box::Hidden; end }].each do |body|
  body.call
rescue NameError, TypeError => e
  puts "#{e.class}: #{e.message}"
end
Warning[:deprecated] = false
p Old
