def try = (p yield) rescue puts("#{$!.class}: #{$!.message}")
try { eval("__FILE__", nil, nil) }
try { eval("[__FILE__, __LINE__]", binding, "name.rb", 7) }
try { eval("[__FILE__, __LINE__]") }
try { eval("1", nil, "x\0y") }
try { eval("1", nil, 3) }
try { eval("1", nil, "x", "y") }
try { eval("__LINE__", nil, "x", 2.9) }
try { Object.new.instance_eval("1", "x\0y") }
try { String.class_eval("[self, __FILE__]", "of.rb", 3) }
