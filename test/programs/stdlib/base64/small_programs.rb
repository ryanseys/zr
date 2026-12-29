require "base64"

# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "encode64 wraps at sixty characters strict encode64 does" do
  puts Base64.encode64("hello world")
  puts Base64.encode64("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa")
  puts Base64.strict_encode64("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa")
  puts Base64.decode64(Base64.encode64("round trip"))
  puts Base64.urlsafe_encode64("ab")
  puts Base64.urlsafe_decode64("YWI")
  puts Base64.strict_decode64("aGVsbG8=")
end

part "feature with no ruby half falls through to the static ext" do
  # A feature with no Ruby half falls through to the static-ext table, which is
  # the ordinary case for most extensions.

  p Base64.encode64("hi")
end

part "in tree base64 over two args raises argument error at" do
  # The in-tree Base64 ext checks arity at runtime (a rescuable
  # ArgumentError) via `arity!`.

  begin
    Base64.encode64("a", "b")
  rescue ArgumentError
    puts "argerr"
  end
end
