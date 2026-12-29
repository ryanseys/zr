def encodings(*, **) = IO.pipe(*, **) { |r, w| p [r.external_encoding, r.internal_encoding, w.external_encoding] }
encodings(external_encoding: "utf-8", internal_encoding: "utf-16le")
encodings(external_encoding: "euc-jp")
encodings(encoding: "euc-jp:utf-8")
encodings(nil, encoding: "euc-jp")
encodings("euc-jp", "utf-8")
begin
  encodings("utf-8", external_encoding: "utf-8")
rescue => e
  p e
end
# zr-test: needs pipes
