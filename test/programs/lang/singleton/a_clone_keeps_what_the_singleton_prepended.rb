module Loud
  def say = [:loud, super]
end
module Quiet
  def say = [:quiet, super]
end
class Voice
  def say = :voice
end
voice = Voice.new
voice.extend(Quiet)
voice.singleton_class.prepend(Loud)
def voice.say = [:own, super]
copy = voice.clone
p voice.say, copy.say, copy.singleton_class.include?(Quiet)
p copy.singleton_class.ancestors.drop(2).first(2)
def copy.say = :changed
p voice.say, copy.say
kind = Class.new { def self.say = :kind }
kind.singleton_class.prepend(Loud)
p kind.clone.say, kind.dup.say
