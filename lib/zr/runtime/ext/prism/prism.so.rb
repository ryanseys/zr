# frozen_string_literal: true
# shareable_constant_value: literal

# Derived from prism's C (MIT); see THIRD_PARTY_NOTICES.md.

require_relative "ruby"

# Init_prism (extension.c): the Prism constant and the singleton methods
# that prism's C extension defines, implemented by the Ruby port. A gem's
# own Ruby part then finds Prism as it would after the C extension loads.
module Prism
  VERSION = Ruby::Dump::VERSION.join(".").b.freeze
  AST_VERSION = Ruby::Dump::AST_VERSION

  class << self
    def lex(...) = Ruby.lex(...)
    def lex_file(...) = Ruby.lex_file(...)
    def parse(...) = Ruby.parse(...)
    def parse_file(...) = Ruby.parse_file(...)
    def profile(...) = Ruby.profile(...)
    def profile_file(...) = Ruby.profile_file(...)
    def parse_stream(...) = Ruby.parse_stream(...)
    def parse_comments(...) = Ruby.parse_comments(...)
    def parse_file_comments(...) = Ruby.parse_file_comments(...)
    def parse_lex(...) = Ruby.parse_lex(...)
    def parse_lex_file(...) = Ruby.parse_lex_file(...)
    def parse_success?(...) = Ruby.parse_success?(...)
    def parse_failure?(...) = Ruby.parse_failure?(...)
    def parse_file_success?(...) = Ruby.parse_file_success?(...)
    def parse_file_failure?(...) = Ruby.parse_file_failure?(...)
    def dump(...) = Ruby.dump(...)
    def dump_file(...) = Ruby.dump_file(...)
  end

  class StringQuery
    def self.local?(...) = Ruby::StringQuery.local?(...)
    def self.constant?(...) = Ruby::StringQuery.constant?(...)
    def self.method_name?(...) = Ruby::StringQuery.method_name?(...)
    def self.keyword?(...) = Ruby::StringQuery.keyword?(...)
  end

  # prism's C extension has its parser in C, so its Prism has no Ruby. The
  # port's parser is zr's own, out of the program's sight: Prism.constants
  # lists the C extension's names, and a read of Prism::Ruby fails.
  private_constant :Ruby
end
