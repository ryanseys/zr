# frozen_string_literal: true
# shareable_constant_value: literal

# Derived from prism's C (MIT); see THIRD_PARTY_NOTICES.md.
#
# prism's parser in Ruby: a port of prism 2.3.0's C (src/prism.c and its
# helpers), which lib/zr/runtime/ext/prism/prism.so.rb uses in place of the C extension.
# prism is MIT licensed; see the LICENSE.md of the vendored prism gem (vendor/ruby).
require_relative "ruby/parser"
require_relative "ruby/mutation"
require_relative "ruby/dump"
require_relative "ruby/format"
require_relative "ruby/errors_format"
require_relative "ruby/token_lexers"
require_relative "ruby/escapes"
require_relative "ruby/magic_comments"
require_relative "ruby/lexer"
require_relative "ruby/lex_modes"
require_relative "ruby/nodes"
require_relative "ruby/static_literals"
require_relative "ruby/regexp"
require_relative "ruby/parser/core"
require_relative "ruby/parser/blocks"
require_relative "ruby/parser/strings"
require_relative "ruby/parser/patterns"
require_relative "ruby/parser/prefix"
require_relative "ruby/parser/infix"
require_relative "ruby/comments"
require_relative "ruby/xxh3"
require_relative "ruby/ast"
require_relative "ruby/extension"
require_relative "ruby/string_query"
