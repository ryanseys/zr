require "strscan"
def try = (p yield) rescue puts("#{$!.class}: #{$!.message}")
scanner = StringScanner.new("key: 42 -0x1F é")
try { scanner.scan(/(?<name>\w+)(?<none>x)?: /) }
try { [scanner[:name], scanner["none"], scanner.named_captures, scanner.captures, scanner.values_at(0, 1, -1)] }
try { scanner[:other] }
try { scanner.scan_integer }
try { scanner.skip(" ") }
try { scanner.scan_integer(base: 16) }
try { scanner.scan_integer(base: 8) }
try { scanner.scan_until("é") }
try { [scanner.pre_match, scanner.matched, scanner.charpos, scanner.pos, scanner.eos?] }
try { scanner.peek_byte }
