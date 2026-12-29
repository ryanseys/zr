class Each
  include Enumerable

  def each(*args, **keys)
    yield [args, keys]
    yield 1, 2
    yield
    :done
  end
end

each = Each.new
p each.entries(1, k: 2)
p each.entries(k: 2)
p each.entries({ k: 1 })
p each.entries
p each.to_a(1, k: 2)
p each.each_entry(1, k: 2).to_a
p each.reverse_each(1, k: 2).to_a
p each.reverse_each(k: 2).to_a
p each.reverse_each.to_a
seen = []
p each.reverse_each(1, k: 2) { |*given| seen << given }.class
p seen

class NoKeywords
  include Enumerable

  def each(**nil) = yield(1)
end
p NoKeywords.new.entries
%i[entries to_a reverse_each each_entry].each do |name|
  NoKeywords.new.public_send(name, k: 1) { nil }
rescue ArgumentError => e
  p [name, e.message]
end
