def try = (p yield) rescue puts("#{$!.class}: #{$!.message}")
["0x", "0b1_", "1__2", "_1", "1_000", " 12 ", "0o17", "0_8", "09", "1e3", "-0x1F", "+ 1", "--1", ""].each do |text|
  try { [text, Integer(text)] }
  try { [text, Integer(text, 16, exception: false), text.to_i, text.to_i(0)] }
end
["1/3", "1/0", " 1.5 ", "1/3x", "1_0/3", "1e2/3", "0.5/0.25", "/3", ".5", "1."].each do |text|
  try { [text, Rational(text)] }
  try { [text, text.to_r] }
end
