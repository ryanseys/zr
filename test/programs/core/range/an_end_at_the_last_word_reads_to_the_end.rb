# An index past the largest word counts as the largest.
def try = (p yield) rescue puts("#{$!.class}: #{$!.message}")
last = 2**63 - 1
try { [1, 2, 3][1..last] }
try { [1, 2, 3][1...last] }
try { "abc"[1..last] }
try { [1, 2, 3].fill(0, 1..1) }
try { [1, 2, 3][1..(last + 1)] }
try { [1, 2, 3].slice!(1..last) }
try { (1..last).size }
try { (1..last).first(2) }
try { (1..10).max(3) }
try { (1..10).first(-1) }
