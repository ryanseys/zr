# A queue that is initialized refuses to be initialized again, and keeps
# its items. The arguments are read first.
def again(queue, *args)
  queue.send(:initialize, *args)
  p :initialized
rescue => e
  p [e.class, e.message]
end

q = Queue.new
q << 1
again(q)
p [q.size, q.pop]
r = Queue.new([1, 2, 3])
again(r, [9])
again(r, 9)
p [r.size, r.pop]
s = SizedQueue.new(3)
s << :a
again(s, 5)
again(s, 0)
p [s.size, s.max, s.pop]
raw = Queue.allocate
again(raw, [4])
again(raw, [5])
p raw.pop
