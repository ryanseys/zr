# frozen_string_literal: true

require_relative "config"
require_relative "refused"
require_relative "target"
require_relative "library/ports"
require_relative "ext/source"
require_relative "ext/builder"

module Zr
  # The C extensions that a build links into the binary, and runs through
  # zr's C API (lib/zr/runtime/kernel/capi). They come from two places:
  # `ZR_EXT_OBJECTS` gives a bundle's path and objects directly, and
  # `ZR_NATIVE_EXT` names gems whose extension the host ruby compiled
  # when it installed them (`Ext::Source.installed`), or that zr builds
  # (`Ext::Builder`).
  module Ext
    # The extensions of each build's Config and target triple, made once:
    # a build asks at each require that it resolves.
    BUNDLES = ObjectSpace::WeakKeyMap.new #: ObjectSpace::WeakKeyMap[Config, Hash[String, Hash[String, Source]]]

    # The bundles of each build that it did not ask for: those of a port
    # that puts its gem's C first (`wanted`).
    OPTIONAL = ObjectSpace::WeakKeyMap.new #: ObjectSpace::WeakKeyMap[Config, Hash[String, Hash[String, String]]]

    # The gems among `OPTIONAL`'s whose C waits for a require (`waits?`), by
    # name, each with its specification. `source` builds one.
    WAITING = ObjectSpace::WeakKeyMap.new #: ObjectSpace::WeakKeyMap[Config, Hash[String, Hash[String, untyped]]]

    module_function

    # Each extension of the build, by the path of the bundle that a
    # require finds it at: the loader resolves a require to one
    # (`Hir::Build::Loader#extension`), and the link takes its objects.
    # One that waits for a require is nil here: `source` builds it.
    #: (?Config config, ?target: Target) -> Hash[String, Source?]
    def bundles(config = Config.current, target: Target.default)
      (BUNDLES[config] ||= {})[target.triple] ||= begin
        optional = {} #: Hash[String, String]
        waiting = {} #: Hash[String, untyped]
        gems = wanted(config, target).filter_map do |name, (version, asked)|
          [name, asked, specification(name, version)]
        rescue Refused
          raise if asked
        end
        # A gem that has no objects yet takes seconds to build: those that
        # the build asked for build at once.
        found = Builder.at_once(gems) do |name, asked, spec|
          next of_gem(spec, config, target).to_h { |source| [source.bundle, source] } if asked

          sources = ready(spec, config, target)
          rows = sources.to_h { |source| [source.bundle, source] } #: Hash[String, Source?]
          if rows.empty? && waits?(name, spec)
            waiting[name] = spec
            rows = Library::Ports::ALL.fetch(name).extensions.to_h { |feature| ["#{spec.gem_dir}/lib/#{feature}.#{target.dlext}", nil] }
          end
          rows.each_key { |bundle| optional[bundle] = name }
        rescue Refused
          raise if asked

          {} #: Hash[String, Source?]
        end
        (OPTIONAL[config] ||= {})[target.triple] = optional
        (WAITING[config] ||= {})[target.triple] = waiting
        given = config.ext_objects.to_h { |bundle, objects| [bundle, Source.given(bundle, objects)] }
        found.inject(given, :merge).transform_values { |source| source&.for_mode(config.ext_mode) }
      end
    end

    # The extension at `path`, or nil. One that waited for a require is
    # built now, with the others of its gem. Where it does not build, the
    # gem's bundles go, and its port stands in.
    #: (String path, ?Config config, ?target: Target) -> Source?
    def source(path, config = Config.current, target: Target.default)
      all = bundles(config, target: target)
      name = optional_gem(path, config, target: target)
      spec = name && WAITING[config]&.fetch(target.triple)&.delete(name)
      if spec
        sources = begin
          built(spec, [], target)
        rescue Refused
          [] #: Array[Source]
        end
        sources.each { |source| all[source.bundle] = source.for_mode(config.ext_mode) }
        # What is still nil here is a bundle that the gem did not build.
        all.delete_if { |bundle, source| source.nil? && optional_gem(bundle, config, target: target) == name }
        FEATURES[config]&.delete(target.triple)
      end
      all[path]
    end

    # Whether the C of the gem `name`, which zr must compile, waits for a
    # require: its port says what a require finds there
    # (`Library::Ports::Port#extensions`), and this ruby has what a build
    # of it needs, its C headers and the gem's extconf.rb.
    #: (String name, untyped spec) -> bool
    def waits?(name, spec)
      !Library::Ports::ALL.fetch(name).extensions.empty? && !extconfs(spec).empty? &&
        File.file?(File.join(RbConfig::CONFIG["rubyhdrdir"], "ruby.h"))
    end

    # The gem whose port puts its C first, when that is why the build has
    # the bundle at `path`, or nil. The program links such a bundle only
    # when a require reaches it, so a program that never requires the gem
    # carries none of its C, and a program whose gems give that gem itself
    # (a Gemfile.lock's json) uses that gem, with the port.
    #: (String path, ?Config config, ?target: Target) -> String?
    def optional_gem(path, config = Config.current, target: Target.default)
      bundles(config, target: target)
      OPTIONAL[config]&.fetch(target.triple)&.[](path)
    end

    # The gems whose own C extension the build links, each with the version
    # it asks for and whether the build asked for it: the ports that put
    # their gem's C first (`Library::Ports::Port#c_first`), in a build for
    # this host, then the gems that `--native-ext` names. `-NAME` there
    # keeps NAME's port.
    #: (Config config, Target target) -> Hash[String, [String?, bool]]
    def wanted(config, target)
      first = Library::Ports::ALL.select { |_, port| port.c_first && target.native? }
                                 .to_h { |name, port| [name, [port.version, false]] } #: Hash[String, [String?, bool]]
      asked = config.native_ext.reject { |_, version| version == false }
                               .to_h { |name, version| [name, [version || nil, true]] } #: Hash[String, [String?, bool]]
      first.except(*config.native_ext.keys).merge(asked)
    end

    # The extensions of the build by the feature that requires each, its
    # path under its gem's lib/ (`json/ext/parser`), made once.
    FEATURES = ObjectSpace::WeakKeyMap.new #: ObjectSpace::WeakKeyMap[Config, Hash[String, Hash[String, String]]]

    # The bundle of the extension that the build links for `feature`
    # (`json/ext/parser`, `stringio.so`), or nil. It wins over a port of
    # the same C, which a library root holds: `--native-ext` asks for the
    # gem's own C.
    #: (String feature, ?Config config, ?target: Target) -> String?
    def bundle_for(feature, config = Config.current, target: Target.default)
      features(config, target: target)[feature.sub(/\.(?:so|bundle)\z/, "")]
    end

    # The features of the extensions that the build links (`json/ext/parser`).
    #: (?Config config, ?target: Target) -> Array[String]
    def linked_features(config = Config.current, target: Target.default) = features(config, target: target).keys

    # The bundle of each feature that `bundles` has.
    #: (?Config config, ?target: Target) -> Hash[String, String]
    def features(config = Config.current, target: Target.default)
      archdir = "#{RbConfig::CONFIG["archdir"]}/"
      (FEATURES[config] ||= {})[target.triple] ||= bundles(config, target: target).each_key.to_h do |path|
        feature = path.start_with?(archdir) ? path.delete_prefix(archdir) : path[(path.rindex("/lib/").to_i + 5)..].to_s
        [feature.sub(/\.(?:so|bundle)\z/, ""), path]
      end
    end

    # Whether the build links a C extension under one of `roots`: the gem
    # whose roots they are has its C part.
    #: (Array[String] roots, ?Config config, ?target: Target) -> bool
    def linked_under?(roots, config = Config.current, target: Target.default)
      bundles(config, target: target).each_key.any? { |path| roots.any? { |root| path.start_with?("#{root}/") } }
    end

    # The extensions of the installed gem `name` (the newest, or
    # `version`), in this order: the ones that zr builds with the
    # arguments that `config` gives the gem (`ZR_EXT_CONFIG`); the
    # objects or the bundles that the host ruby's install left
    # (`Source.installed`); else the ones that zr builds from the gem's
    # extconf.rb (`Builder`). For another target than this host, zr builds
    # them for that target, as the host ruby compiled its own for the
    # host. Refuses a gem that is not installed, or a host ruby whose C
    # ABI is not the one that zr's C API has.
    #: (String name, String? version, ?Config config, ?target: Target) -> Array[Source]
    def installed(name, version, config = Config.current, target: Target.default) = of_gem(specification(name, version), config, target)

    # The specification of the installed gem `name` (`installed`).
    #: (String name, String? version) -> untyped
    def specification(name, version)
      unless RbConfig::CONFIG["ruby_version"].start_with?("#{ABI}.")
        raise Refused, "--native-ext #{name}: zr's C API is ruby #{ABI}'s, and this ruby is #{RUBY_VERSION}; " \
                       "run zr with a ruby #{ABI}"
      end
      raise Refused, "--native-ext #{name}: this ruby runs without rubygems (--disable-gems), so it finds no installed gem" unless defined?(::Gem::Specification)

      specs = version ? Gem::Specification.find_all_by_name(name, version) : Gem::Specification.find_all_by_name(name)
      # RubyGems' signatures leave out a specification's directories. An
      # installed gem wins over a default gem of its version: its directory
      # has the ext/ that a build reads.
      specs.max_by { |s| [s.version, s.default_gem? ? 0 : 1] } ||
        raise(Refused, "--native-ext #{name}: the gem #{name}#{" #{version}" if version} is not installed in this ruby")
    end

    # The extensions of the gem `spec` (`installed`).
    #: (untyped spec, Config config, Target target) -> Array[Source]
    def of_gem(spec, config, target)
      sources = ready(spec, config, target)
      sources = built(spec, [], target) if sources.empty?
      return sources unless sources.empty?

      raise Refused, "--native-ext #{spec.name}: #{spec.full_name} has no C extension: " \
                     "no compiled one in #{spec.gem_dir} and no extconf.rb to build"
    end

    # The extensions of the gem `spec` that the host ruby compiled, or
    # those that `config` or another target has zr build; empty when there
    # are none that the target can link.
    #: (untyped spec, Config config, Target target) -> Array[Source]
    def ready(spec, config, target)
      dir = spec.gem_dir #: String
      args = config.ext_config[spec.name]
      sources = args || !target.native? ? built(spec, args || [], target) : Source.installed(dir, spec.extension_dir)
      sources = Source.archdir(spec.files, spec.extensions) if sources.empty? && !args && target.native? && spec.default_gem?
      # An ELF binary, static or dynamic, links only objects
      # (`Native::Build.ext_object`); zr's linker relinks a compiled
      # library into a Mach-O binary alone.
      target.object_format == :elf ? sources.select { |source| source.mode == :static } : sources
    end

    # The extensions of the gem `spec`, each built from its extconf.rb with
    # `args` for `target`.
    #: (untyped spec, Array[String] args, ?Target target) -> Array[Source]
    def built(spec, args, target = Target.default)
      Builder.at_once(extconfs(spec)) { |extconf| Builder.new(extconf, args: args, target: target).source(spec.gem_dir) }
    end

    # The path of each extconf.rb of the gem `spec`. A default gem's
    # directory holds no ext/: ruby's own build compiled it.
    #: (untyped spec) -> Array[String]
    def extconfs(spec) = spec.extensions.grep(/extconf\.rb\z/).map { |name| File.join(spec.gem_dir, name) }.select { |path| File.file?(path) }
  end
end
