# frozen_string_literal: true

require_relative "layout"

module Zr
  module Library
    # The gems with a C part that zr implements in Ruby. zr owns each one, as
    # JRuby owns its json: the gem's Ruby half, as the gem ships it, and zr's
    # port of the C half (lib/zr/runtime/ext) come together, at one version.
    #
    # A port with `vendored: true` is vendored as a gem at zr's version
    # (vendor/ruby/lib/ruby/gems/<Layout::API>/gems/<name>-<version>, which
    # `zr-dev vendor` writes). It comes before ruby's own library on the
    # load path, as rubygems activates an installed gem over a default gem.
    # One with `vendored: false` has its Ruby half in ruby's own library at the
    # same version (psych, openssl), or has no Ruby half (zlib).
    #
    # Some versions are newer than the ones that the pinned ruby ships:
    # docs/reference/differences-from-ruby.md lists them.
    module Ports
      # One port: the gem's version, the versions whose C interface the port
      # implements (rubygems requirements, joined with ", ", read only when
      # a build selects another version of the gem; Ports.requirement),
      # whether vendor/ holds the gem, and whether a build for this host
      # links the gem's own C extension in place of the port (`c_first`,
      # lib/zr/ext.rb): the port then serves only where that C cannot run
      # or build (wasm, another target with no toolchain, a ruby that lacks
      # the gem) and the compiler that eval support carries. `extensions`
      # names what a require of that C finds, for a gem whose C zr may have
      # to compile (ruby's own build compiled the others): so a program
      # that requires none of them does not wait for it.
      # @rbs skip -- typed in sig/zr/library/ports.rbs
      Port = Data.define(:version, :compat, :vendored, :c_first, :extensions)

      #: (String version, ?compat: String, ?vendored: bool, ?c_first: bool, ?extensions: Array[String]) -> Port
      def self.port(version, compat: "~> #{version}", vendored: true, c_first: false, extensions: [])
        Port.new(version: version, compat: compat, vendored: vendored, c_first: c_first, extensions: extensions)
      end

      ALL = {
        # A gem in vendor/, over a port in lib/zr/runtime/ext.
        "prism" => port("2.3.0", c_first: true, extensions: %w[prism/prism]),
        # json 2.20 to 3.2 have the same C interface; the port acts as each
        # where they differ (ext/json/ext).
        "json" => port("3.3.2", compat: ">= 2.20, < 3.4", c_first: true, extensions: %w[json/ext/generator json/ext/parser]),
        # psych and openssl keep their ports first: their own C loads a
        # dylib that is not the system's (libyaml, libssl), which a binary
        # cannot carry.
        "psych" => port("5.5.4", vendored: false),
        "bigdecimal" => port("4.1.4", c_first: true, extensions: %w[bigdecimal]),
        "digest" => port("3.3.1", vendored: false, c_first: true),
        "syslog" => port("0.4.0", c_first: true, extensions: %w[syslog_ext]),
        "ffi" => port("1.17.4", c_first: true, extensions: %w[ffi_c]),
        "openssl" => port("4.1.0", vendored: false),
        "nkf" => port("0.3.0", c_first: true, extensions: %w[nkf]),
        "fiddle" => port("1.1.9"),
        "racc" => port("1.8.1", c_first: true, extensions: %w[racc/cparse]),
        "debug" => port("1.13.3"),
        "rbs" => port("4.4.0", c_first: true, extensions: %w[rbs_extension]),
        # The C of the pinned ruby's default gem, in lib/zr/runtime/ext. Its Ruby half,
        # if any, is ruby's own at the same version.
        "date" => port("3.7.1", vendored: false, c_first: true),
        "stringio" => port("3.2.3", vendored: false, c_first: true),
        "strscan" => port("3.2.1", vendored: false, c_first: true),
        "zlib" => port("3.3.3", vendored: false, c_first: true),
        # io-console keeps its port first: its own C tests RB_TYPE_P(io, T_FILE),
        # a tag that zr's IO does not carry, so IO#cursor queries nothing
        # (W18 L4); its tests pass 35 of 39 with that C, and 39 with the port.
        "io-console" => port("0.9.6", vendored: false),
        "etc" => port("1.5.1", vendored: false, c_first: true),
        "fcntl" => port("1.3.0", vendored: false, c_first: true)
      }.freeze #: Hash[String, Port]

      # The rubygems requirement of a port's `compat`.
      #: (String compat) -> Gem::Requirement
      def self.requirement(compat) = Gem::Requirement.new(*compat.split(", "))

      # The lib directory of each gem that vendor/ holds, in the order a
      # require searches them.
      #: () -> Array[String]
      def self.roots = ALL.filter_map { |name, port| lib(name, port.version) if port.vendored }

      # The lib directory of port `name` in vendor/.
      #: (String name, ?String version) -> String
      def self.lib(name, version = ALL.fetch(name).version) = File.join(Layout.gem_root(name, version), "lib")
    end
  end
end
