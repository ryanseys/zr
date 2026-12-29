# A Hash keeps one shared frozen copy of each String key, and `-str` returns
# the shared String of its text. When nothing uses the shared String any
# more, a collection frees it.
def shared_keys(round)
  hash = {}
  200.times { |i| hash["shared key #{round} #{i}"] = i }
  hash.size
end

def shared_copies(round)
  200.times.sum { |i| (-"shared copy #{round} #{i}").size.clamp(1, 1) }
end

p 150.times.sum { |round| shared_keys(round) }
p 150.times.sum { |round| shared_copies(round) }
GC.start
# ruby keeps some thousands of them until a later collection.
p ObjectSpace.each_object(String).count { |text| text.start_with?("shared key ", "shared copy ") } < 20_000

# The ones that something uses stay the one String of their text.
kept = Array.new(100) { |i| -"kept #{i}" }
GC.start
p kept.each_with_index.all? { |text, i| text.equal?(-"kept #{i}") }
one = 1
hash = { "kept #{one}" => one }
p hash.keys.first.equal?(kept[1])
