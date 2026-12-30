# typed: true

# Ruby's and Prism's types where Sorbet's own say less than RBS's, which
# zr's code is written for. `bin/sorbet` gives this file to Sorbet.

#: type boolish = untyped

# As in RBS, an element is not nilable: the reader knows that it is there.
class Array
  #: () -> Elem
  #: (Integer) -> Array[Elem]
  def last(count = T.unsafe(nil)); end

  #: () -> Elem
  #: (Integer) -> Array[Elem]
  def first(count = T.unsafe(nil)); end

  #: () -> Elem
  #: (Integer) -> Array[Elem]
  def pop(count = T.unsafe(nil)); end

  #: () -> Elem
  #: (Integer) -> Array[Elem]
  def shift(count = T.unsafe(nil)); end

  #: (Integer) -> Elem
  #: (Range[untyped]) -> Array[Elem]
  #: (Integer, Integer) -> Array[Elem]
  def [](index, count = T.unsafe(nil)); end

  #: (*untyped) ?{ (Elem) -> untyped } -> Integer
  def index(*value, &block); end

  #: (*untyped) -> Array[untyped]
  def zip(*others); end

  #: (*untyped) ?{ (untyped, untyped) -> untyped } -> untyped
  def max(*count, &block); end
end

class Hash
  #: (untyped) -> untyped
  def [](key); end

  #: (untyped) -> untyped
  #: (untyped, untyped) -> untyped
  #: (untyped) { (untyped) -> untyped } -> untyped
  def fetch(key, default = T.unsafe(nil), &block); end

  #: (untyped) -> bool
  def key?(key); end

  #: (Hash[untyped, untyped]) -> bool
  def self.ruby2_keywords_hash?(hash); end

  #: (Hash[untyped, untyped]) -> Hash[untyped, untyped]
  def self.ruby2_keywords_hash(hash); end
end

class Set
  #: (untyped) -> bool
  def include?(value); end
end

class String
  #: (untyped, ?untyped) -> String
  def [](index, count = T.unsafe(nil)); end

  #: (untyped, ?Integer) -> String
  def byteslice(index, count = T.unsafe(nil)); end

  #: (String, ?offset: Integer) -> Array[untyped]
  def unpack(format, offset: 0); end

  #: (String, ?offset: Integer) -> untyped
  def unpack1(format, offset: 0); end

  #: (Integer) -> Integer
  def getbyte(index); end
end

class MatchData
  #: (untyped) -> String
  #: (Integer, Integer) -> Array[String]
  def [](index, count = T.unsafe(nil)); end
end

class Time
  #: () -> Integer
  def tv_sec; end

  #: () -> Integer
  def tv_nsec; end
end

module Kernel
  #: (untyped, ?untyped) -> bool
  def self.load(path, wrap = T.unsafe(nil)); end
end

class SyntaxError
  #: () -> String?
  def path; end
end

class IO
  #: (*untyped, **untyped) ?{ (IO) -> untyped } -> untyped
  def self.popen(*command, **options, &block); end
end

class File
  #: (untyped) -> bool
  def self.absolute_path?(path); end
end

class Dir
  #: (Integer) ?{ () -> untyped } -> untyped
  def self.fchdir(descriptor, &block); end
end

class Fiber
  #: (?blocking: bool, ?storage: untyped) { (?) -> untyped } -> void
  def initialize(blocking: false, storage: nil, &block); end
end

class IO::Buffer
  #: type int_get_type = Symbol

  #: type float_get_type = Symbol

  PAGE_SIZE = T.let(0, Integer)

  #: (?Integer, ?Integer) -> String
  def get_string(offset = 0, length = 0); end

  #: (String, ?Integer) -> Integer
  def set_string(bytes, offset = 0); end

  #: (*untyped) -> untyped
  def copy(*args); end

  #: (*untyped) -> untyped
  def clear(*args); end

  #: (untyped, Integer) -> untyped
  def get_value(type, offset); end

  #: (untyped, Integer, untyped) -> Integer
  def set_value(type, offset, value); end
end

class Class
  #: () -> String
  def name; end
end

class Module
  #: () -> String
  def name; end
end

module GC
  #: (**untyped) -> Hash[Symbol, untyped]
  def self.config(**options); end
end

module Marshal
  #: (untyped, ?untyped, ?freeze: bool) -> untyped
  def self.load(source, proc = T.unsafe(nil), freeze: false); end
end

module Process
  #: (*Integer) -> [Integer, Process::Status]
  def self.wait2(*options); end

  #: (Integer, ?Symbol) -> untyped
  def self.clock_gettime(clock, unit = T.unsafe(nil)); end
end

class Ractor
  #: () -> bool
  def self.main?; end
end

module RBS; end

module RBS::Unnamed
  ENVClass = Sorbet::Private::Static::ENVClass
end

module Prism
  #: type node = Prism::Node

  #: type lex_compat_token = untyped

end
