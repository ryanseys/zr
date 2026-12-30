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
# zr-test: env LC_ALL=C
