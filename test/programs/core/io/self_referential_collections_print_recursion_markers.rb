# Pre-15.2 both of these self-deadlocked on the collection's own
# non-reentrant payload Mutex.
#
# The two rings the program prints are the two it leaves alive.
# At exit: cycle leak: 2 objects (Array x1, Hash x1)

a = [1, 2]
a << a
puts a

h = { k: 1 }
h[:me] = h
puts h

# A nest of a hundred levels that comes back to its start and to itself.
ring = []
deep = 100.times.inject(ring) { |inner, _| [inner] }
ring << deep << ring
p deep.inspect == "#{"[" * 101}[...], [...]#{"]" * 101}"
p deep == deep.dup, deep.hash == deep.dup.hash
