h = {a: 1, b: 2, c: 3}
p h.select { h.delete(:c); true }, h
h = {a: 1, b: 2, c: 3}
p h.reject { |k, v| h.delete(:c); v == 1 }

# A key that changed after it was stored: a walk still takes its pair out or
# replaces the value, and shift takes it out, all without a lookup.
def changed
  key = [1]
  hash = { key => 1, b: 2 }
  key << 2
  hash
end
p changed.transform_values! { |v| v + 10 }, changed.transform_values(&:to_s)
p changed.select! { |_, v| v == 2 }, changed.keep_if { false }, changed.reject! { true }, changed.delete_if { |_, v| v == 1 }
p changed.select { false }, changed.reject { |_, v| v == 1 }, changed.transform_values! { |v| v if v == 2 }.compact!
h = changed
p h.shift, h.shift, h.shift, h
member = [1]
set = Set[member, 5]
member << 2
p set.dup.delete_if { |x| x != 5 }, set.reject! { true }, set

# The block can freeze or empty the receiver.
h = { a: 1, b: 2 }
begin
  h.delete_if { h.freeze }
rescue => e
  p e.class, h
end
h = { a: 1, b: 2 }
p h.delete_if { h.clear }, h.transform_values! { 3 }

# A Hash that is used as a queue: each shift starts where the last one was.
h = {}
200_000.times { |i| h[i] = i }
sum = 0
while (pair = h.shift)
  sum += pair[1]
  h[-1] = 1 if sum == 1
end
p sum, h, h.first
h[7] = 8
p h.first
