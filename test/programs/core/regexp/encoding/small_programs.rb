# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a binary subject matches no word boundary and no posix" do
  p "\xB5".b =~ /\b/
  p "\xB5".b =~ /[[:word:]]/
  p "\xC2\xB5".b =~ /[[:word:]]/
  p "\xC2\xB5".b.scan(/\b/).size
end

part "a text with a byte past ascii is scanned once and the" do
  # A text with one byte past ASCII, matched many times, then changed
  # under the memo: the scan's answer follows the bytes.
  text = "id=1 café id=2 id=3"
  p text.scan(/id=(\d+)/).flatten, text.ascii_only?, text.scan(/caf./)
  text.sub!("café", "cafe")
  p text.ascii_only?, text.scan(/caf./), text =~ /é/
  text << "é"
  p text.ascii_only?, text.scan(/caf./), text.index(/é/)
  b = text.b
  p b.ascii_only?, b.force_encoding("UTF-8").ascii_only?
  u = "abc".encode("UTF-16LE")
  p u.ascii_only?, u.force_encoding("UTF-8").ascii_only?, u.force_encoding("UTF-16LE").ascii_only?
  r = /a/
  p r.match?("a"), r.match?("é a"), r.match?("a".b), r.match?("é a".b), r.match?("xa".encode("Shift_JIS"))
end

part "ascii escape inside a bracket class folds past ascii" do
  p "ſ" =~ /[\w]/i
  p "K" =~ /[\w]/i
  p "ſ" =~ /[\w&&[a-z]]/i
  p "K" =~ /(?a)[[:word:]]/i
  p "ſ" =~ /[a-z\w]/i
  p "ſ" =~ /[^\W]/i
end

part "class under i folds across ascii as onigmo does" do
  # Under /i a class folds a character across ASCII (s and the long s, k and
  # the Kelvin sign) only where the class holds it by something other than
  # \w, [[:word:]], \p{ASCII} or a POSIX bracket read as ASCII.
  chars = ["s", "S", "ſ", "k", "K", "K", "é", "É", "ǅ", "ß", "ss", "1", "_", " ", "µ", "Μ"]
  pats = [/[\w]/i, /[\W]/i, /[^\w]/i, /[^\W]/i, /[a-z]/i, /[k]/i, /[s]/i, /[\w&&[^a-z]]/i, /[[:alpha:]]/i, /[[:^alpha:]]/i,
          /(?a)[[:alpha:]]/i, /(?a)[[:^alpha:]]/i, /(?u)[\w]/i, /[\p{ASCII}]/i, /[\P{ASCII}]/i, /[\d\w]/i, /[[:word:]]/i, /[ſ]/i,
          /[K]/i, /\w/i, /[a-z\W]/i, /[[:lower:]]/i, /(?a)[[:upper:]]/i, /[\s\w]/i, /[\w-]/i, /[-\w]/i, /[\wµ]/i,
          /[^[:^word:]]/i, /[[\w]]/i, /[a[\w]]/i, /(?i:[\w])/, /[\h]/i, /(?d)[\w]/i, /\A[\w]+\z/i]
  pats.each do |re|
    puts "#{re.inspect}: #{chars.map { |c| (c =~ re) ? 1 : 0 }.join}"
  end
end

part "regexp new refuses a third argument" do
  begin
    p Regexp.new("a", nil, "n").encoding.name
  rescue ArgumentError, TypeError => e
    p e.class
  end
end

part "the fixedencoding and noencoding bits count and the source" do
  # `Regexp.new(string, integer)`: the integer's FIXEDENCODING and
  # NOENCODING bits count, as rb_reg_initialize_str reads them, and the
  # encoding comes from the source and its escapes as rb_reg_preprocess
  # finds it -- a non-ASCII source fixes it, `\xff` in a UTF-8 source is an
  # invalid multibyte escape, `/n` with a non-ASCII character refuses, and
  # the source keeps US-ASCII when it is plain ASCII. None of it shows as
  # an instance variable.
  [0, 16, 32, 33, 48, 64, 7, 23].each do |o|
    ["a", "é", "\\xff"].each do |s|
      r = begin
        Regexp.new(s, o)
      rescue RegexpError => e
        next p [o, s, e]
      end
      p [o, s, r.options, r.encoding, r.fixed_encoding?, r.inspect, r.source.encoding]
    end
  end
  p Regexp.new(/a/u).options, Regexp.new(/a/n).options, Regexp.new(/a/u).encoding, Regexp.new(/a/n).encoding
  p /a/n.instance_variables, /a/u.instance_variables, Regexp.new("a", 16).instance_variables
end
