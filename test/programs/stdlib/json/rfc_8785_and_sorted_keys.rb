require "json"
def try = (p yield) rescue puts("#{$!.class}: #{$!.message}")
try { JSON.generate({ b: 1, a: [1.0, 1e30, 1e-7, 0.000001, -0.0, 333333333.33333329, 4.5] }, rfc8785: true) }
try { JSON.generate({ "\u{1F600}" => 1, "\uFB33" => 2, 3 => 4, a: 5 }, rfc8785: true) }
try { JSON.generate([Float::NAN], rfc8785: true) }
try { JSON.generate([10**400], rfc8785: true) }
try { JSON.generate([], rfc8785: true, indent: " ") }
try { JSON.generate({ b: 1, a: { d: 1, c: 2 } }, sort_keys: true) }
try { JSON.generate({ 1 => 1, "1" => 2 }, allow_duplicate_key: true) }
try { JSON.generate("</script><!-- \u2028", script_safe: true) }
try { JSON.pretty_generate([1, { a: [2], b: {}, c: [] }]) }
begin
  JSON.parse("{\"a\": [1,\n x]}")
rescue JSON::ParserError => e
  p e.message, e.line, e.column, e.json_path
end
