# A timezone object converts by its utc_to_local and local_to_utc, which
# get a Time::tm.
class Zone
  attr_reader :seen

  def initialize(offset) = (@offset = offset; @seen = [])
  def utc_to_local(time) = (@seen << time.class; time + @offset)
  def local_to_utc(time) = (@seen << time.class; time - @offset)
  def name = "Zone"
  def inspect = "#<Zone>"
end
zone = Zone.new(19_800)
time = Time.new(2027, 1, 2, 3, 4, 5, in: zone)
p time, time.utc_offset, time.zone, time.to_i
p Time.at(0, in: zone), Time.at(0, in: zone).utc_offset
p (time + 86_400).day, time.round.zone, time.dup.zone
p zone.seen.uniq
begin
  Time.new(2027, 1, 1, in: Object.new)
rescue => e
  puts e.class, e.message.sub(/0x\h+/, "0x")
end
