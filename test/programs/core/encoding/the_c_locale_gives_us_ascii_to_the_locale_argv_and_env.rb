p Encoding.locale_charmap
p Encoding.find("locale")
p Encoding.default_external
p Encoding.find("external")
p Encoding.aliases["locale"]
p ENV["HOME"].encoding
p ENV.to_h.values.first.encoding
# A value that is not ASCII is BINARY.
ENV["ZR_E"] = "\u00e9"
p ENV["ZR_E"], ENV["ZR_E"].encoding
# inspect shows a character only in the locale's encoding, which is also
# that of the C library's messages. A frame's label keeps its own.
p "\u00e9", [:"\u00e9"], { "\u00e9": 1 }
p :"\u00e9".inspect.encoding, { "\u00e9": 1 }.inspect.encoding
p((File.open("no_file") rescue $!.message.encoding))
def é = caller_locations(0)[0].label
p é, é.encoding
# zr-test: env LC_ALL=C
