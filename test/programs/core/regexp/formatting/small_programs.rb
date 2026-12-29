# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "an escape byte is written 033 e or x1b and matches the" do
  s = "a\e[31mred\e[0mb"
  puts s.gsub(/\033\[[0-9;]*[A-Za-z]/, "")

  t = "x\033y"
  puts (t =~ /\033/).inspect
  puts t.match?(/\033/)

  u = "p\x1bq"
  puts (u =~ /\x1b/).inspect
end

part "an octal escape is the byte it names not a backreference" do
  # A Ruby octal escape `\033` is the ESC byte, not a group-0 backreference;
  # it must compile and match rather than raising "Invalid back reference".

  s = "a\e[31mred\e[0mb"
  puts s.gsub(/\033\[[0-9;]*[A-Za-z]/, "")
  puts ("x\033y" =~ /\033/).inspect
end

part "matchdata in container" do
  a001 = ["aa".match(/a/), "bb".match(/b/)]
  p a001[0][0]
  p a001.map { |m001| m001[0] }
  h001 = { x: "zz".match(/z/) }
  p h001[:x][0]
  m = "hello world".match(/(\w+)\s(\w+)/)
  arr = [m]
  p arr[0][1]
  p arr[0][2]
  p arr[0].class.to_s
  p arr[0].to_s
  p arr.first.inspect
end

part "matchdata inspect shows groups and regexp string methods" do
  p "hello".match(/l(l)o/)
  p "2024-01".match(/(?<y>\d+)-(?<m>\d+)/)
  p "hello".start_with?(/he/)
  p "hello".start_with?(/ell/)
  p "hello".byteindex(/l+/)
  p "hello".byterindex(/l+/)
end

part "matchdata reports each group s text offsets pre match and" do
  m = /(\w+)(\s+)(\w+)/.match("hello world")
  puts m.offset(0).inspect
  puts m.offset(1).inspect
  puts m.offset(3).inspect
  puts m.begin(1)
  puts m.end(1)
  puts m.begin(3)
  puts m.end(3)
  puts m[0]
  puts m[1]
  puts m[3]
  puts m.pre_match.inspect
  puts m.post_match.inspect
  puts m.captures.inspect
  puts m.to_a.inspect

  m2 = "xx-yy".match(/(\w+)-(\w+)/)
  puts m2.begin(2)
  puts m2.end(2)
  puts m2.pre_match.inspect
  puts m2.post_match.inspect

  puts "abc".match(/z/).nil?
end

part "named captures disable numbered groups" do
  # When a regexp contains a named group, ruby stops plain `(...)` groups from
  # capturing at all (onig's dont-capture-group behavior): group 1 of
  # /(\d+)(?<tail>\w+)/ is `tail`, and `captures` holds only the named one. zr
  # compiles the pattern with plain groups still capturing, so md[1], captures,
  # and begin(1) all answer for the wrong group.
  md = "foo123bar".match(/(\d+)(?<tail>\w+)/)
  puts md[0].inspect
  puts md[1].inspect
  puts md[:tail].inspect
  puts md.names.inspect
  puts md.captures.inspect
  puts md.named_captures.inspect
  puts md.begin(1)

  both_plain = "foo123bar".match(/(\d+)(\w+)/)
  puts both_plain.captures.inspect
end

part "regex unanchored class seq" do
  # Unanchored class-sequence patterns (e.g. /\w\w/, /(.)(.)/ ) can
  # match at position 0. Ruby picks the match that starts first, and
  # the longest one of those that start at the same position.
  puts ("abc" =~ /\w\w/).inspect
  puts ("abc def" =~ /\w\w/).inspect
  puts "abc def".scan(/(.)(.)/).inspect

  # Greedy still works.
  puts ("aaabbb" =~ /a+/).inspect
  puts "aaabbb".scan(/a+/).inspect
  puts "aaa-bbb-ccc".scan(/\w+/).inspect
end

part "source inspect to s and options answer through a variable" do
  # Regexp values render: #source/#inspect/#to_s/#options work through a
  # variable (the literal-resolution arm read node attributes the variable
  # lacks), p/puts print a Regexp, and boxed Regexps render inside containers.
  a = /hello\d+/
  p a.source
  p a
  p a.inspect
  p a.to_s
  p(/x/.source)
  p [/a/, /b/]
  p(/abc/.inspect)
  p(/abc/.to_s)
  p /abc/
  puts /abc/
  b = /ca.e/im
  p b
  p b.to_s
  c1 = /pat/ix
  p c1.options
  p c1.source
end
