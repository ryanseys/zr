p $stdin.gets
p gets
p ARGF.read(5)
p STDIN.read
p $stdin.eof?
p ARGF.filename

# An object that is no IO reads for Kernel and ARGF, which send it the
# method that the program called.
class Own
  attr_reader :log

  def initialize = @log = []

  %i[gets readline getc getbyte readbyte read eof? eof pos tell pos= seek rewind fileno to_i to_io binmode closed?].each do |name|
    define_method(name) { |*args, **keys| (@log << [name, *args, *keys]) && "#{name}!" }
  end
  def readlines(*) = [__method__]
  def each_line = yield(1, 2)
  def readpartial(size) = @log << [:readpartial, size]
end
$stdin = own = Own.new
p gets, gets("", chomp: true), readline, readlines
p ARGF.gets, ARGF.readline(3), ARGF.getc, ARGF.readchar, ARGF.getbyte, ARGF.readbyte, ARGF.read, ARGF.read(4), ARGF.to_a
p ARGF.eof?, ARGF.eof, ARGF.pos, ARGF.tell, ARGF.seek(1, :SET), ARGF.rewind, ARGF.fileno, ARGF.to_i, ARGF.to_io, ARGF.binmode, ARGF.closed?
p((ARGF.pos = 5), (ARGF.readpartial(6) rescue $!))
ARGF.each_line { |*parts| p parts }
p own.log
