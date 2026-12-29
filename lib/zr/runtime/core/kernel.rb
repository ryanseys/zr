# frozen_string_literal: true

# Kernel's conversion and convenience methods.
module Kernel
  # rb_exec_recursive_outer for Array#hash, Hash#hash and Struct#hash: the
  # block's hash of `obj`, unless the walk meets an object that it is
  # inside of. Then the outermost call gives `recursed`, a hash that the
  # caller makes without the elements, so equal recursive structures hash
  # the same.
  def self.outer_hash(obj, recursed)
    Primitive.attr! :hidden
    fiber = Fiber.current
    tag = Primitive.zr_hidden_get(fiber, :__hash_outer__)
    if tag
      throw tag if Primitive.zr_recursive_enter(obj, :hash)

      begin
        return yield
      ensure
        Primitive.zr_recursive_leave(obj, :hash)
      end
    end
    tag = Object.new
    Primitive.zr_state_set(fiber, :__hash_outer__, tag)
    Primitive.zr_recursive_enter(obj, :hash)
    begin
      met = true
      value = catch(tag) do
        v = yield
        met = false
        v
      end
      met ? recursed : value
    ensure
      Primitive.zr_recursive_leave(obj, :hash)
      Primitive.zr_state_set(fiber, :__hash_outer__, nil)
    end
  end

# rb_hash of one element inside outer_hash: a `hash` that may call
# back runs under a guard of the element, as obj_any_hash runs it
# under rb_exec_recursive_outer, so two objects whose own `hash`
# methods hash each other end the walk. The guard has its own key,
# so an Array element still meets its own outer_hash.
def self.element_hash(x)
  Primitive.attr! :hidden
  return Primitive.zr_rb_hash(x) if Integer === x || String === x || Symbol === x || Float === x || NilClass === x

  tag = Primitive.zr_hidden_get(Fiber.current, :__hash_outer__)
  return Primitive.zr_rb_hash(x) unless tag
  throw tag if Primitive.zr_recursive_enter(x, :hash_element)

  begin
    Primitive.zr_rb_hash(x)
  ensure
    Primitive.zr_recursive_leave(x, :hash_element)
  end
end

def <=>(other) = equal?(other) || self == other ? 0 : nil

  def loop
    return to_enum(:loop) { Float::INFINITY } unless block_given?

    begin
      while true
        yield
      end
    rescue StopIteration => e
      e.send(:result)
    end
  end

  def exit(status = true)
    raise SystemExit.new(exit_status(status), +"exit")
  end

  # How a conversion message shows a value: nil, true and false as
  # themselves, and any other value by its class. An anonymous class
  # shows its path in place of a name, as rb_builtin_class_name returns.
  # A user's own `==` never decides this, so the two singletons are
  # compared by identity.
  def conversion_name(value)
    Primitive.attr! :hidden
    nil.equal?(value) || true.equal?(value) || false.equal?(value) ? value.inspect : Primitive.zr_real_class(value).to_s
  end
  private :conversion_name

  # The messages of CRuby's rb_no_implicit_conversion, rb_cant_convert and
  # rb_cant_convert_invalid_return (error.c), for `raise TypeError, ...`.
  # Each names the value as conversion_name does, in UTF-8 as
  # rb_enc_raise makes it.
  def no_implicit_conversion(value, type)
    Primitive.attr! :hidden
    "no implicit conversion of #{conversion_name(value)} into #{type}".force_encoding(Encoding::UTF_8)
  end

  # The message of CRuby's rb_error_arity (error.c), for `raise
  # ArgumentError, ...`. `expected` is a count, a Range, or an endless
  # Range for "N+".
  def wrong_arity(given, expected)
    Primitive.attr! :hidden
    shown = expected.is_a?(Range) && expected.end.nil? ? "#{expected.begin}+" : expected
    "wrong number of arguments (given #{given}, expected #{shown})"
  end

  def cant_convert(value, type)
    Primitive.attr! :hidden
    "can't convert #{conversion_name(value)} into #{type}".force_encoding(Encoding::UTF_8)
  end

  # The conversion method `method` of `value` gave `result`, which is no
  # `type`.
  def cant_convert_gives(value, type, method, result)
    Primitive.attr! :hidden
    name = conversion_name(value)
    "can't convert #{name} into #{type} (#{name}##{method} gives #{conversion_name(result)})".force_encoding(Encoding::UTF_8)
  end
  private :no_implicit_conversion, :wrong_arity, :cant_convert, :cant_convert_gives

  # The message goes to stderr immediately; the SystemExit contains it.
  def abort(*args)
    raise ArgumentError, wrong_arity(args.size, 0..1) if args.size > 1

    # rb_f_abort: with no message, the error being handled is reported.
    if args.empty?
      Primitive.zr_error_print_m($!) if $!
      raise SystemExit.new(1, +"exit")
    end

    IO.c_puts($stderr, [Primitive.zr_str_operand(args[0])])
    raise SystemExit.new(1, args[0])
  end

  # A literal name is resolved when the program is compiled. A computed
  # one is found when the call runs, as ruby finds it.
  #
  # rubygems, which ruby loads as it starts, puts its own Ruby method in
  # Kernel#require, and Kernel.require stays the C one.
  def self.require(name) = required(name)

  def require(path)
    Primitive.attr! :ruby
    Kernel.required(path)
  end

  # A require's search and load, which Kernel#require and Kernel.require
  # share.
  def self.required(name)
    Primitive.attr! :hidden
    feature = File.path(name)
    # rb_ractor_require: the main ractor calls `require` on nil, unless
    # the feature is loaded already (rb_feature_provided_ractor_safe).
    if Primitive.zr_ractor_task_p_m
      return Ractor.send(:on_main) { provided?(feature) ? false : nil.send(:require, feature) }
    end

    return false if preloaded?(feature) || parserless?(feature)
    return gems_loaded if gems_lazy?(feature)

    # A listed file that a require is running now goes on, so the
    # kernel waits for that require.
    listed = feature_listed(feature)
    return false if listed.is_a?(String) && Primitive.zr_feature_loader(listed).nil?

    path = feature_path(feature)
    return false if path.nil? && listed == :bare
    return gems_booted(path) if feature == GEM_BOOT

    load_file(path, feature, 0)
  end

  # Whether $LOADED_FEATURES has the file of `feature`, which no require is
  # loading now. A name that is relative to the current directory is not
  # looked for.
  def self.provided?(feature)
    Primitive.attr! :hidden
    return false if feature.start_with?("./", "../")

    listed = feature_listed(feature)
    listed.is_a?(String) && Primitive.zr_feature_loader(listed).nil?
  end

  # RbConfig's DLEXT and rubyarchdir, which a require needs also where no
  # library has loaded rbconfig (--disable-gems). ext/rbconfig.rb gives
  # them from the same facts.
  def self.dlext
    Primitive.attr! :hidden
    RUBY_PLATFORM.include?("darwin") ? "bundle" : "so"
  end

  def self.archdir
    Primitive.attr! :hidden
    "#{rubylibdir}/#{RUBY_PLATFORM}"
  end

  # ruby's library directory, as the start's $LOAD_PATH names it.
  def self.rubylibdir
    Primitive.attr! :hidden
    "#{Primitive.zr_hidden_get(ENV, :__zr_prefix__)}/lib/ruby/#{Primitive.zr_hidden_get(Kernel, :__zr_ruby_lib_version__)}"
  end

  # Whether ruby's library directory is on $LOAD_PATH. ruby finds the
  # files of its library only through $LOAD_PATH, so a program that takes
  # the directory off loads none of them by a name, not even one that it
  # has loaded: rb_feature_p reads $LOAD_PATH too.
  def self.library_on_load_path?
    Primitive.attr! :hidden
    dir = rubylibdir
    $LOAD_PATH.include?(dir) || $LOAD_PATH.any? { |entry| File.expand_path(entry) == dir }
  end

  # CRuby's rb_feature_p for the name as it was written, before any file
  # is found. The entry of $LOADED_FEATURES that is the name (a name with
  # no extension with `.rb`), or a $LOAD_PATH directory joined to it. Else
  # :bare when the list has a name with no extension as it is, or with the
  # native extension: ruby then looks only for a `.rb` file, which still
  # loads, and no file is not an error. Else nil.
  def self.feature_listed(feature)
    Primitive.attr! :hidden
    # The list holds names in the file system's encoding.
    feature = File.send(:os_name, feature)
    bare = File.extname(feature).empty?
    name = bare ? "#{feature}.rb" : feature
    # IS_SOEXT: a native name is .so or .o, or the platform DLEXT.
    partial = bare ? [feature, "#{feature}.so", "#{feature}.o", "#{feature}.#{dlext}"].uniq : []
    dirs = feature.start_with?("/", "./", "../", "~") ? {} : nil
    listed = nil
    $LOADED_FEATURES.each do |entry|
      entry = entry.to_s
      dirs ||= $LOAD_PATH.to_h { |dir| [load_dir(dir), true] }
      return entry if feature_entry?(entry, name, dirs)

      listed = :bare if partial.any? { |n| feature_entry?(entry, n, dirs) }
    end
    listed
  end

  # Whether `entry` of $LOADED_FEATURES is `name`, or one of `dirs` joined
  # to it.
  def self.feature_entry?(entry, name, dirs)
    Primitive.attr! :hidden
    return true if entry == name

    entry.end_with?(name) && entry[-name.size - 1] == "/" && dirs.key?(entry[0, entry.size - name.size - 1])
  end

  # A $LOAD_PATH entry as ruby searches it: expanded, and by its real path,
  # so the file that a symlinked directory holds is stored under the
  # directory it names.
  #
  # Ruby keeps the expanded load path and the real path of each entry
  # (load_path_check_cache), so a search does not resolve them again; a
  # name that is no directory yet is resolved again next time.
  def self.load_dir(dir)
    Primitive.attr! :hidden
    load_dirs(dir).last
  end

  # `[expanded, real]` for the $LOAD_PATH entry `dir`. An absolute entry
  # that is a directory keeps its pair; a relative one depends on the
  # working directory, and a missing one may appear.
  def self.load_dirs(dir)
    Primitive.attr! :hidden
    dir = File.path(dir)
    kept = Primitive.zr_hidden_get(self, :load_dirs) || Primitive.zr_state_set(self, :load_dirs, {})
    found = kept[dir]
    return found if found

    plain = File.expand_path(dir)
    real = File.realpath(plain) if File.directory?(plain)
    pair = [plain, real || plain].freeze
    kept[dir] = pair if real && dir.start_with?("/")
    pair
  end

  # syntax_suggest's detailed_message loads its search, which needs
  # prism, for each SyntaxError. The search reads only an error with a
  # path, which a program without the compiler cannot get, so there the
  # method returns the message as it is.
  def self.parserless?(feature)
    Primitive.attr! :hidden
    feature == "syntax_suggest/api" && !defined?(::Zr::Eval) && Primitive.zr_caller_file&.end_with?("/syntax_suggest/core_ext.rb")
  end

  # The name is taken from the directory of the file that calls, by its
  # real path, as ruby's rb_current_realfilepath: a file loaded through a
  # symlink requires relative to the file the link names. A compiled-in
  # file that is not there now keeps the path it was loaded by.
  def require_relative(name)
    file = Primitive.zr_caller_file
    # Code of an eval that names no file has none. A file of eval support
    # that such code loads gives a whole path (Build#relative_in_file).
    if file.nil? || (Primitive.zr_caller_eval_p && file.start_with?("(eval") && !Primitive.zr_hidden_loading_path)
      raise LoadError, +"cannot infer basepath"
    end

    file = File.realpath(file) if File.exist?(file)
    path = File.expand_path(File.path(name), File.dirname(file))
    Kernel.load_file(Kernel.feature_path(path), path, 1)
  end

  # A load runs the file each time, and finds it exactly: a path that
  # says where it starts, else a file under a $LOAD_PATH directory, else
  # one under the working directory.
  #
  # A `wrap` runs the file under a module: the one given, or a new one
  # for any other true value. Its constants and methods go there, and
  # its self is a clone of main that the module extends.
  def load(name, wrap = false)
    feature = File.path(name)
    # rb_ractor_load: the main ractor loads the file for any other one.
    if Primitive.zr_ractor_task_p_m
      if wrap.is_a?(Module) && !Primitive.zr_class_owned_by_main_m(wrap)
        raise Ractor::IsolationError, "Can not load into a module that was created by a non-main Ractor"
      end

      return Ractor.send(:on_main) { Kernel.load_entry(feature, wrap) }
    end

    Kernel.load_entry(feature, wrap)
  end

  # rb_load_entrypoint: a load's search and run.
  def self.load_entry(feature, wrap)
    Primitive.attr! :hidden
    path = Kernel.search(feature) || (Kernel.loadable?(feature) && File.expand_path(feature))
    return Kernel.load_file(path, feature, 2) unless wrap

    Kernel.missing(feature, 2) unless path
    mod = wrap.is_a?(Module) ? wrap : Module.new
    return Primitive.zr_unimplemented(+"load with a wrap module") unless defined?(::Zr::Eval)

    code = ::Zr::Eval.current.compile(File.read(path), path, 1, [], false)
    top = TOPLEVEL_BINDING.receiver.clone.extend(mod)
    # rb_top_main_class: main's `include`, `public`, `private` and
    # `define_method` in a wrapped load act on the wrapper module, not
    # Object. With no names, `public` and `private` stay main's own.
    %i[include public private define_method].each do |name|
      top.define_singleton_method(name) do |*args, &block|
        return super(*args, &block) if args.empty? && name != :include

        Warning.warn("#{Primitive.zr_warn_position}warning: main.#{name} in the wrapped load is effective only in wrapper module\n") if $VERBOSE
        mod.send(name, *args, &block)
      end
      top.singleton_class.send(:private, name)
    end
    Kernel.run_code(code, top, Primitive.zr_wrap_cref(mod))
    true
  end

  # The file that a require of `feature` runs, or nil, as the compiler
  # resolves a literal name. A name with no `.rb` refers to a file that
  # ends in it. A native extension's name, or a name with no extension
  # that no Ruby file has, also refers to the port of that extension.
  def self.feature_path(feature)
    Primitive.attr! :hidden
    return search(feature) if feature.end_with?(".rb")

    found = search("#{feature}.rb")
    return found if found

    # A C extension that the program links, by any name that ruby's
    # require gives it: `parser`, `parser.so` or `parser.bundle`.
    linked = native_file(feature)
    return linked if linked && Primitive.zr_unit_for(linked)
    return nil unless feature.end_with?(*NATIVE_EXTS) || File.extname(feature).empty?

    port_file(feature)
  end

  # The suffixes of a native extension's name.
  NATIVE_EXTS = %w[.so .bundle .dylib .o].freeze
  private_constant :NATIVE_EXTS

  # The port of the C extension `feature` (`digest/md5`, `digest/md5.so`):
  # its `<feature>.so.rb` under a root of this runtime's ports (`*`), as
  # the build's Loader#native finds it. ruby's archdir comes after its
  # library, so this comes after every root's Ruby file.
  def self.port_file(feature)
    Primitive.attr! :hidden
    ext = NATIVE_EXTS.find { |suffix| feature.end_with?(suffix) }
    name = "#{ext ? feature.delete_suffix(ext) : feature}.so.rb"
    library_roots[0].each do |dir|
      next unless dir.start_with?("*")

      path = linked_c?(name) ? nil : found_in(dir.delete_prefix("*"), name)
      return path if path
    end
    nil
  end

  # The name that ruby lists the C extension under whose port is at
  # `path` (`<feature>.so.rb` under a root of ports): its file in ruby's
  # archdir, `<archdir>/<feature>.<dlext>`, as rb_provide_feature lists
  # it. nil for any other path. A port that the program does not carry
  # is found under the root's real path (found_in), which differs from
  # the root as the build wrote it where the install moved, so both count.
  def self.port_feature(path)
    Primitive.attr! :hidden
    return nil unless path.end_with?(".so.rb")

    library_roots[0].each do |dir|
      next unless dir.start_with?("*")

      load_dirs(dir.delete_prefix("*")).uniq.each do |base|
        root = "#{base}/"
        return "#{archdir}/#{path.delete_prefix(root).delete_suffix(".so.rb")}.#{dlext}" if path.start_with?(root)
      end
    end
    nil
  end

  # `name` looked for as ruby looks: a path that says where it starts is
  # taken from there; any other name under each $LOAD_PATH directory and
  # the library the program was compiled against.
  # rb_backtrace: a `\tfrom <location>` line on standard error for each
  # frame of the C method that calls it and of its callers.
  def self.c_backtrace
    Primitive.attr! :hidden
    caller(1).each { |line| STDERR.write("\tfrom #{line}\n") }
    nil
  end

  def self.search(name)
    Primitive.attr! :hidden
    return found(File.expand_path(name)) if name.start_with?("/", "./", "../", "~")

    # The library that the program was compiled against lists the roots
    # of the gems whose C the program links and of this runtime's ports
    # of C, an empty line, then the others. The
    # ports come before $LOAD_PATH: an installed copy of such a gem that
    # rubygems activates has a C part that no program here can load. The
    # others come after it, as ruby's own library does, so a directory the
    # program adds can shadow them. A root marked `=` (ruby's arch
    # directory, where a default gem's linked C is) gives only the files
    # compiled into the program, and a root of zr's ports of C (`*`)
    # nothing for a feature whose C the program links there. ruby's
    # library, by the path that the build compiled it from, counts only
    # while its directory is on $LOAD_PATH.
    ports, libraries = library_roots
    libraries -= [compiled_rubylibdir] unless library_on_load_path?
    dirs = ports + $LOAD_PATH.map { |dir| File.path(dir) } + libraries
    dirs.each do |dir|
      path = if dir.start_with?("=") then compiled_in(dir.delete_prefix("="), name)
             elsif dir.start_with?("*") then linked_c?(name) ? nil : found_in(dir.delete_prefix("*"), name)
             else found_in(dir, name)
             end
      next unless path

      # A gem whose C the program links and the runtime's own copy of its
      # Ruby files: the copy that the program was compiled with runs.
      return path unless ports.include?(dir) && !Primitive.zr_unit_for(path)

      return (ports + libraries).filter_map { |root| compiled_in(root.delete_prefix("=").delete_prefix("*"), name) }.first || path
    end
    nil
  end

  # `name` under `dir`, when the program was compiled with that file.
  def self.compiled_in(dir, name)
    Primitive.attr! :hidden
    path = under(dir, name)
    path if Primitive.zr_unit_for(path)
  end

  # Whether the program links the C extension of the feature `name`
  # (`digest/sha1.rb`, `digest/sha1.so`) under a root marked `=`.
  def self.linked_c?(name)
    Primitive.attr! :hidden
    # A name with a byte that is no character (`require "\xff"`) never
    # meets a pattern, which would raise.
    bundle = "#{name.delete_suffix(".rb").delete_suffix(".so").delete_suffix(".bundle")}.#{Kernel.dlext}"
    library_roots[0].any? { |dir| dir.start_with?("=") && compiled_in(dir.delete_prefix("="), bundle) }
  end

  # ruby's library directory under the home that the build compiled it
  # from (lib/zr/load_tables.rb), as the roots that the build lists name it.
  def self.compiled_rubylibdir
    Primitive.attr! :hidden
    "#{built_home}/lib/ruby/#{Primitive.zr_hidden_get(Kernel, :__zr_ruby_lib_version__)}"
  end

  # The roots that the build lists, split once: the ports of C, then the
  # other libraries.
  def self.library_roots
    Primitive.attr! :hidden
    Primitive.zr_hidden_get(self, :library_roots) || begin
      lines = Primitive.zr_load_names(0).split("\n")
      cut = lines.index("") || lines.size
      Primitive.zr_state_set(self, :library_roots, [lines[0, cut].freeze, (lines[(cut + 1)..] || []).freeze].freeze)
    end
  end

  # Runs code that the eval support compiled for a string (`compile`)
  # with `self_` and `cref`, in a new top-level scope. The tree-walking
  # interpreter gives no machine code but the string, which it walks
  # now (Zr::Eval::Interpreter#walk_code).
  # `box` is the Ruby::Box that walked code runs in, or nil for main;
  # compiled code carries its box in its frames (zr_box_stamp).
  def self.run_code(code, self_, cref, box = nil)
    Primitive.attr! :hidden
    return Primitive.zr_eval_run(code, self_, cref, nil, nil) if code.is_a?(Array)

    ::Zr::Eval.current.walk_code(code, self_, cref, top_scope, box)
  end

  # A scope with no locals, as a file's toplevel has.
  def self.top_scope
    Primitive.attr! :hidden
    Primitive.zr_own_binding
  end

  # `name` under the directory `dir`, by the directory's real path as
  # ruby stores it. A file compiled into the program under the path as
  # written is found there too, so it never needs a compile at run time.
  def self.found_in(dir, name)
    Primitive.attr! :hidden
    plain_dir, real_dir = load_dirs(dir)
    real = under(real_dir, name)
    return real if Primitive.zr_unit_for(real)

    plain = plain_dir == real_dir ? real : under(plain_dir, name)
    return plain if !plain.equal?(real) && Primitive.zr_unit_for(plain)

    found(real)
  end

  # File.expand_path(name, dir) for an expanded `dir`.
  def self.under(dir, name)
    Primitive.attr! :hidden
    name.start_with?("/", "~") ? File.expand_path(name, dir) : File.send(:normalized, "#{dir}/#{name}")
  end

  # `path`, when the program was compiled with that file or it is there
  # and readable. Ruby skips a file that it cannot read, as rb_find_file
  # does, so a require of it is a LoadError.
  def self.found(path)
    Primitive.attr! :hidden
    # A file below the home has the build's name whether the program
    # carries it or reads it from disk (`on_disk`, through
    # `File.os_path`), so a require by either path loads it once.
    built = as_built(path)
    built if Primitive.zr_unit_for(built) || loadable?(built)
  end

  # `path` as the build wrote it, where it is under the home that the
  # program runs with (ZR_HOME or ZR_PREFIX, core/env.rb) and that home is
  # not the one that the build compiled from (`Paths::HOME_SHOWN`, /zr,
  # for an install): the same file under the build's home. So a require
  # by the path on this machine finds the file compiled in, and loads it
  # once.
  def self.as_built(path)
    Primitive.attr! :hidden
    built = built_home
    home = Primitive.zr_hidden_get(ENV, :__zr_prefix__)
    return path if home.nil? || home == built || !path.start_with?("#{home}/")

    "#{built}#{path.byteslice(home.bytesize..)}"
  end

  # The inverse of `as_built`, for a file that the program does not carry
  # and reads from disk (a require that rubygems leaves for the run time):
  # a path below the build's root (/zr for an install) below the root of
  # the home that the program runs with, where that is another root.
  # Every call that gives the OS a path goes through it
  # (`File.os_path`), so the two roots are read once, after boot has set
  # the prefix (core/env.rb).
  def self.on_disk(path)
    Primitive.attr! :hidden
    roots = Primitive.zr_hidden_get(self, :disk_roots)
    unless roots
      home = Primitive.zr_hidden_get(ENV, :__zr_prefix__)
      return path unless home

      built = built_home.delete_suffix(HOME_TAIL)
      real = home.end_with?(HOME_TAIL) ? home.delete_suffix(HOME_TAIL) : built
      roots = Primitive.zr_state_set(self, :disk_roots, (built == real ? [nil, nil] : ["#{built}/", real]).freeze)
    end
    below, real = roots
    return path unless below && path.start_with?(below)

    "#{real}#{path.byteslice((below.bytesize - 1)..)}"
  end

  # The home (ruby's tree) below a zr root.
  HOME_TAIL = "/vendor/ruby"
  private_constant :HOME_TAIL

  # The home of ruby's library as the build wrote its paths
  # (lib/zr/load_tables.rb). core/env.rb reads it at boot, before Regexp.
  def self.built_home
    Primitive.attr! :hidden
    homes = Primitive.zr_load_names(12)
    cut = homes.index("\n")
    cut ? homes[0, cut] : homes
  end

  # The home on the machine that built the program, or nil for a build
  # with a path root.
  def self.build_home
    Primitive.attr! :hidden
    homes = Primitive.zr_load_names(12)
    cut = homes.index("\n")
    cut && cut + 1 < homes.size ? homes[(cut + 1)..] : nil
  end

  # rb_file_load_ok: a path that is there, readable and no directory; a
  # FIFO or a device loads too, and its read waits as any read does.
  def self.loadable?(path)
    Primitive.attr! :hidden
    Primitive.zr_path_kind(File.send(:os_path, path)) > 1 && File.readable?(path)
  end

  # The feature of Gem's autoload in a program that compiles at run time
  # (Hir::Preludes.gem_autoloads): it loads rubygems, bundled_gems and the
  # program's gems.
  GEM_BOOT = "zr/rubygems"
  private_constant :GEM_BOOT

  # ruby loads rubygems and bundled_gems before a program's first line, so
  # a require of either returns false. Where Gem is still an autoload of
  # GEM_BOOT, the require loads them as the first use of Gem would. A
  # require that read rubygems.rb itself would run its `module Gem`, whose
  # autoload would require rubygems again.
  def self.gems_lazy?(feature)
    Primitive.attr! :hidden
    %w[rubygems bundled_gems].include?(feature.delete_suffix(".rb")) && Object.autoload?(:Gem) == GEM_BOOT
  end

  # The load of GEM_BOOT. While it runs, it is the autoload's file, so the
  # `module Gem` of rubygems.rb defines Gem. It is a runtime file, so it
  # leaves no entry in $LOADED_FEATURES, which has rubygems as ruby's has.
  def self.gems_booted(path)
    Primitive.attr! :hidden
    loaded = load_file(path, GEM_BOOT, 0)
    $LOADED_FEATURES.delete(path)
    loaded
  end

  def self.gems_loaded
    Primitive.attr! :hidden
    Object.const_get(:Gem)
    false
  end

  # Whether ruby loaded `feature` before the program, by any of its names.
  def self.preloaded?(feature)
    Primitive.attr! :hidden
    # By its bytes: a name with a byte that is no character is no error.
    suffix = %w[.rb .so .bundle].find { |ext| feature.end_with?(ext) }
    Primitive.zr_load_names(2).split("\n").include?(suffix ? feature.delete_suffix(suffix) : feature)
  end

  # Whether a require of `feature` would read no file, because the
  # runtime contains it already or an earlier require read it.
  # `autoload` calls this: ruby keeps no entry for such a feature and
  # declares only the name. A name that matches no file is not loaded,
  # so it keeps its entry and raises where the constant is read. `file` is
  # the file that a require of it would read (`feature_file`), or nil.
  def self.loaded_feature?(feature, file)
    Primitive.attr! :hidden
    preloaded?(feature) || (!file.nil? && Primitive.zr_table_member_p($LOADED_FEATURES, file))
  end

  # The path that a require of `feature` would read, or nil when no file
  # of that name is on any load path. An autoload keeps this next to the
  # feature as it was written, so that a require of the same file is
  # recognised by any name. Ruby finds the file again each time; here it
  # is found once.
  def self.feature_file(feature)
    Primitive.attr! :hidden
    path = feature_path(feature)
    path && (port_feature(path) || path)
  rescue LoadError
    nil
  end

  # A require (kind 0), require_relative (1) or load (2) of the file at
  # `path`, which `feature` gave: its compiled toplevel when the program
  # was compiled with the file, or the file compiled now. A feature that
  # ruby includes but this runtime has no file for is a refusal.
  def self.load_file(path, feature, kind)
    Primitive.attr! :hidden
    return missing(feature, kind) unless path

    # rb_get_path gives the file to the system in its encoding (UTF-8
    # here), and that is the name the file runs and is listed under.
    path = File.send(:os_name, path)
    # An autoload of this feature stops waiting however the file arrives:
    # through an earlier require, or through this one once it ends. Ruby
    # calls `rb_feature_provided` again each time it checks whether an
    # entry is pending. This is the same check, done once, where both the
    # name and its resolved file are available. A file that is still
    # loading is not provided yet.
    listed = kind == 2 ? path : port_feature(path) || path
    if kind != 2 && Primitive.zr_table_member_p($LOADED_FEATURES, listed) && Primitive.zr_feature_loader(listed).nil?
      Primitive.zr_autoload_provided(feature, listed)
      return false
    end

    real_path!(path)
    script_lines!(path)
    # A file that a require is running now goes on to the kernel, which
    # waits for that require as ruby does.
    loaded = Primitive.zr_require_computed(path, Primitive.zr_unit_for(path) || compile(path), kind)
    Primitive.zr_autoload_provided(feature, listed) if kind != 2
    loaded
  end

  # SCRIPT_LINES__: while the program has that Hash, each file that a
  # require or a load runs puts its lines there under its path, in the
  # encoding of its magic comment (UTF-8 with none), as ruby's parser
  # does as it reads the file.
  def self.script_lines!(path)
    Primitive.attr! :hidden
    return unless Object.const_defined?(:SCRIPT_LINES__, false)

    table = Object.const_get(:SCRIPT_LINES__, false)
    return unless table.is_a?(Hash)

    source = File.binread(path)
    first, second = source.lines.first(2)
    comment = first&.start_with?("#!") ? second : first
    name = comment && comment[/coding[:=][ \t]*([\w.-]+)/, 1]
    encoding = begin
      name ? Encoding.find(name) : Encoding::UTF_8
    rescue ArgumentError
      Encoding::UTF_8
    end
    table[path] = source.force_encoding(encoding).lines
  rescue SystemCallError
    nil
  end

  # The real path of each file that a require or a load ran, by the path
  # that its frames show. Ruby fixes it as the file loads, so a later
  # chdir, or the removal of a symlink, does not change it.
  REAL_PATHS = {}
  private_constant :REAL_PATHS

  def self.real_path!(path)
    Primitive.attr! :hidden
    REAL_PATHS[path] ||= begin
      File.realpath(path)
    rescue SystemCallError
      path
    end
  end

  # The real path of the file that a frame shows as `path`: the one that a
  # load fixed, else that of a file the program was compiled with, from
  # the starting directory. A name that no file has (an eval's own) has
  # none.
  def self.real_path_of(path)
    Primitive.attr! :hidden
    return REAL_PATHS[path] if REAL_PATHS.key?(path)

    start = Primitive.zr_start_dir
    full = File.expand_path(path, start.is_a?(String) ? start : "/")
    return nil unless path.start_with?("/") || Primitive.zr_path_kind(full) == 2

    REAL_PATHS[path] = begin
      File.realpath(full)
    rescue SystemCallError
      full
    end
  end

  # A name that matches no file: ruby's LoadError, a built-in extension,
  # or a refusal for a feature that ruby includes but this runtime has no
  # file for. An entry of the table contains the reason after a tab when
  # there is one, and that reason is the full refusal message.
  def self.missing(feature, kind)
    Primitive.attr! :hidden
    if kind == 0
      name = feature.delete_suffix(".rb").delete_suffix(".so")
      row = Primitive.zr_load_names(1).lines(chomp: true).find { |line| line.split("\t", 2).first == name }
      return builtin_extension(name) if row && name.start_with?("enc/")

      Primitive.zr_unloadable(row.split("\t", 2)[1] || "require of #{feature.inspect}") if row
      # A C extension that is there but does not load: ruby's error is
      # dlopen's, with no path.
      native = native_file(feature)
      raise LoadError, "#{native}: a C extension, which zr cannot load" if native
    end
    error = LoadError.new("cannot load such file -- #{feature}")
    error.instance_variable_set(:@path, feature)
    raise error
  end

  # The C extension file that a require of `feature` finds, or nil: the
  # name with the native extension (for `.so` too, as ruby maps it).
  def self.native_file(feature)
    Primitive.attr! :hidden
    dlext = ".#{Kernel.dlext}"
    ext = File.extname(feature)
    return nil unless ext.empty? || ext == ".so" || ext == dlext

    search(ext.empty? ? "#{feature}#{dlext}" : feature.delete_suffix(ext) + dlext)
  end

  # An encoding or transcoder extension of ruby's, which this runtime has
  # built in. Like ruby's require of the extension, it returns true the
  # first time, and lists the file where ruby has it.
  def self.builtin_extension(name)
    Primitive.attr! :hidden
    path = "#{archdir}/#{name}.#{dlext}"
    return false if $LOADED_FEATURES.include?(path)

    $LOADED_FEATURES << path
    true
  end

  # vm_respond_to for a program's own respond_to?: whether `obj` responds
  # to `name`. A respond_to? that takes one parameter gets one, and ruby
  # warns that the signature is deprecated; one that takes more than two
  # is an error.
  def self.respond_to_asked(obj, name)
    Primitive.attr! :hidden
    asks = Kernel.instance_method(:method).bind_call(obj, :respond_to?)
    arity = asks.arity
    raise ArgumentError, "respond_to? must accept 1 or 2 arguments (requires #{arity})" if arity > 2
    return obj.respond_to?(name, true) unless arity == 1

    if !$VERBOSE.nil? && Warning[:deprecated]
      shown = asks.owner.singleton_class? ? "#{obj}." : "#{asks.owner}#"
      Primitive.zr_warn_here_m("#{shown}respond_to?(:#{name}) uses the deprecated method signature, which takes one parameter")
      if (path, line = asks.source_location)
        Warning.warn("#{path}:#{line}: warning: respond_to? is defined here\n", category: :deprecated)
      end
    end
    obj.respond_to?(name)
  end

  # A require of `path` while a require runs it. From the thread that
  # runs it (`same`), it is a circular require: ruby warns under $VERBOSE,
  # with the backtrace, and returns false. From another thread, it waits,
  # asleep as ruby waits on the file's lock, and returns nil, so the
  # kernel looks again.
  def self.feature_busy(path, same)
    Primitive.attr! :hidden
    unless same
      sleep 0.001
      return nil
    end
    if $VERBOSE
      # load.c: one warning with the backtrace in it, each frame the oldest
      # first as rb_backtrace_each writes it (two spaces after `in`, the
      # method's own name), and rb_warning puts the warning's prefix
      # before the whole text again.
      locations = caller_locations(0)
      frames = locations.reverse.map { |at| [at.path, at.lineno, at.label.sub(/(\A|in )\S*?[#.](?=\S+\z)/) { $1 }] }
      # A require that the compiler bound has no frame of its own: its
      # frame is at the line that wrote it.
      site = locations.first
      frames << [site.path, site.lineno, "require"] if site && !site.label.end_with?("require")
      text = +"#{Primitive.zr_warn_position}warning: loading in progress, circular require considered harmful - #{path}"
      frames.each { |file, line, name| text << "\n\tfrom #{file}:#{line}:in  '#{name}'" }
      Primitive.zr_warn_here_m("#{text}\n")
    end
    false
  end

  # The kernel asks here before a require or an autoload runs a file at
  # `path`, where rubygems' Kernel#require activates the file's gem. The
  # program's gem manifest answers once rubygems has loaded
  # (lib/zr/runtime/lib/zr/gem_manifest.rb); before that, nothing does,
  # and the manifest activates the gems of the files loaded until then.
  def self.activating(path)
    Primitive.attr! :hidden
    Primitive.zr_hidden_get(self, :__activate__)&.call(path)
  end

  # Whether a require that the build resolved runs its file at once: the
  # `require` that `recv` finds is ruby's own, or rubygems' (the one that
  # the gem manifest keeps as `__require__`). Otherwise the require calls
  # the program's `require` (lib/zr/hir/build/requires.rb, `heard`). A
  # file of ruby's library (`library`) does not run at once while its
  # directory is off $LOAD_PATH: the require searches, as ruby's does.
  def self.plain_require?(recv, library = false)
    Primitive.attr! :hidden
    Primitive.zr_plain_require_p_m(recv, Primitive.zr_hidden_get(self, :__require__), library && !library_on_load_path?)
  end

  # A file that the program was not compiled with, compiled by the
  # compiler that a program with a computed require links in.
  def self.compile(path)
    Primitive.attr! :hidden
    return Primitive.zr_unimplemented(+"require of a file the program was not compiled with") unless defined?(::Zr::Eval)

    # The kernel knows the port of an extension by this directory
    # (zr_loading_internal), as it knows one compiled in by the build's.
    Primitive.zr_hidden_get(self, :ext_dir) || Primitive.zr_state_set(self, :ext_dir, "#{load_dir(Primitive.zr_load_names(3))}/")
    ::Zr::Eval.current.compile_file(path)
  end

  # `END { }` runs this block once, and it registers the body. The
  # interpolation of a `/#{...}/o` regexp runs in it too, once.
  def self.post_exe
    Primitive.attr! :hidden
    yield
  end

  # `END { }` registers its body here: rb_set_end_proc, which refuses a
  # ractor other than the main one in its own words.
  def self.end_proc(&block)
    Primitive.attr! :hidden
    raise Ractor::IsolationError, +"can not use END{} in non-main Ractors" if Primitive.zr_ractor_task_p_m
    Primitive.zr_at_exit_add(block)
  end

  def at_exit(&block)
    raise ArgumentError, +"called without a block" unless block
    raise Ractor::IsolationError, +"can not call at_exit from non-main Ractors" if Primitive.zr_ractor_task_p_m

    Primitive.zr_at_exit_add(block)
  end

  def tap
    yield self
    self
  end

  def then
    return to_enum(:then) { 1 } unless block_given?

    yield self
  end
  alias yield_self then

  # The `exception:` keyword of Integer(), Float(), Rational() and
  # Complex() is true or false (rb_bool_expected).
  def exception_flag(value)
    Primitive.attr! :hidden
    return value if value == true || value == false

    raise ArgumentError, "expected true or false as exception: #{value.inspect}"
  end
  private :exception_flag

  def Integer(arg, base = 0, exception: true)
    Primitive.attr! :ruby
    exception = exception_flag(exception)
    value = arg
    base = implicit_integer(base)
    # rb_convert_to_integer, step by step.
    unless base.zero? || value.is_a?(String)
      value = String.try_convert(value)
      unless value
        return nil unless exception

        raise ArgumentError, +"base specified for non string value"
      end
    end
    case value
    when String then return string_integer(value, base, exception)
    when Integer then return value
    when Float
      return nil if !exception && !value.finite?

      return value.to_i
    when nil
      return nil unless exception

      raise TypeError, cant_convert(value, "Integer")
    end
    # to_int under rb_protect: an error, a throw, a break or a return out
    # of it, or a value that is no Integer, passes on to to_str, then to
    # to_i.
    whole = Primitive.zr_protect(nil) { value.to_int if value.respond_to?(:to_int) }
    return whole if whole.is_a?(Integer)

    text = String.try_convert(value)
    return string_integer(text, base, exception) if text

    unless exception
      converted = Primitive.zr_protect(nil) { value.to_i if value.respond_to?(:to_i) }
      return converted if converted.is_a?(Integer)
      raise TypeError, cant_convert_gives(value, "Integer", :to_int, whole) unless whole.nil?

      return nil
    end
    raise TypeError, "can't convert #{conversion_name(value)} into Integer" unless value.respond_to?(:to_i)

    converted = value.to_i
    return converted if converted.is_a?(Integer)

    raise TypeError, cant_convert_gives(value, "Integer", :to_i, converted)
  end

  # rb_str_convert_to_inum for Integer(): the whole text in `base`.
  # rb_must_asciicompat comes first, so a wide String raises whatever
  # `exception:` says.
  def string_integer(text, base, exception)
    Primitive.attr! :hidden
    raise Encoding::CompatibilityError, "ASCII incompatible encoding: #{text.encoding}" unless text.encoding.ascii_compatible?

    n = parse_integer(text, base)
    return n if n
    return nil unless exception

    raise ArgumentError, "invalid value for Integer(): #{text.inspect}"
  end
  private :string_integer

  # rb_String: to_str, else to_s, each as rb_check_funcall calls it.
  def String(value)
    converted = String.try_convert(value)
    return converted if converted

    converted = Primitive.zr_check_call(value, :to_s)
    return converted if String === converted

    raise TypeError, cant_convert(value, "String") if converted.nil?

    raise TypeError, cant_convert_gives(value, "String", :to_s, converted)
  end

  # rb_Array: to_ary, else to_a, else the value alone. If either returns
  # nil, the next is tried; if either returns a non-Array, it is refused.
  def Array(value)
    converted = Array.try_convert(value)
    return converted if converted

    # rb_check_to_array: to_a as rb_check_funcall finds it, a private
    # one too.
    converted = Primitive.zr_check_call(value, :to_a)
    return converted if converted.is_a?(Array)
    raise TypeError, cant_convert_gives(value, "Array", :to_a, converted) unless converted.nil?

    [value]
  end


  # The current thread sleeps `duration` seconds, or until `wakeup`
  # with no duration. It returns the seconds slept, rounded.
  def sleep(duration = (forever = true; nil))
    # rb_f_sleep: a non-blocking fiber sleeps through its scheduler.
    if (scheduler = Fiber.current_scheduler)
      began = Process.clock_gettime(Process::CLOCK_REALTIME, :second)
      forever ? scheduler.kernel_sleep : scheduler.kernel_sleep(duration)
      return Process.clock_gettime(Process::CLOCK_REALTIME, :second) - began
    end
    duration = IO.send(:time_interval, duration)
    # The return value is whole seconds of the wall clock: time(2) after
    # minus time(2) before, as rb_f_sleep counts them.
    began = Process.clock_gettime(Process::CLOCK_REALTIME, :second)
    deadline = duration.nil? ? nil : Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond) + (duration * 1e9).to_i
    Thread.current.send(:wait, deadline, false, resume: true)
    Process.clock_gettime(Process::CLOCK_REALTIME, :second) - began
  end

  def itself = self

  def clone(freeze: nil)
    Primitive.attr! :ruby
    Primitive.zr_obj_clone(self, freeze)
  end

  # warning.rb's Kernel#warn and rb_warn_m: the messages as `puts` writes
  # them, after the position `uplevel` frames above this call. A category
  # that the program turned off writes nothing.
  def warn(*msgs, uplevel: nil, category: nil)
    Primitive.attr! :ruby
    unless category.nil?
      # rb_to_symbol_type: a Symbol, or what `to_sym` makes one.
      unless category.is_a?(Symbol)
        raise TypeError, "no implicit conversion of #{conversion_name(category)} into Symbol" unless category.respond_to?(:to_sym)

        symbol = category.send(:to_sym)
        unless symbol.is_a?(Symbol)
          raise TypeError, cant_convert_gives(category, "Symbol", :to_sym, symbol)
        end
        category = symbol
      end
      return nil unless Warning[category]
    end
    return nil if msgs.empty? || $VERBOSE.nil?

    text = msgs.first
    unless msgs.size == 1 && uplevel.nil? && text.is_a?(String) && text.end_with?("\n")
      text = +""
      unless uplevel.nil?
        level = implicit_integer(uplevel)
        raise ArgumentError, "negative level (#{level})" if level.negative?

        # rb_warn_m starts `level` levels above its caller, and the first
        # frame there that is not `<internal:` code gives the position.
        at = caller_locations(level + 1)&.find { |frame| !frame.path&.start_with?("<internal:") }
        text << (at&.path ? "#{at.path}:#{at.lineno}: warning: " : "warning: ")
      end
      IO.send(:each_line_of, msgs) { |*parts| text.concat(*parts) }
    end
    # Warning itself writes the text, as rb_warning_string does there, so a
    # Warning#warn that calls super does not come back to itself.
    return Primitive.zr_write_error_m(text) if equal?(Warning)

    Warning.send(:emit, text, category)
    nil
  end

  private

  # An Integer argument as CRuby's NUM2LONG reads one: an Integer, a
  # truncated Float, or the value that `to_int` returns.
  def implicit_integer(value)
    Primitive.attr! :hidden
    return value if value.is_a?(Integer)
    raise TypeError, no_implicit_conversion(value, "Integer") if value.nil? || !value.respond_to?(:to_int)

    # rb_to_int: what to_int gives must be an Integer.
    converted = value.to_int
    return converted if converted.is_a?(Integer)

    raise TypeError, cant_convert_gives(value, "Integer", :to_int, converted)
  end

  # rb_num2dbl: a number as a Float, or what `to_f` makes one. A String,
  # or a special constant that is no number, does not convert.
  def implicit_float(value)
    Primitive.attr! :hidden
    return value.to_f if value.is_a?(Integer) || value.is_a?(Rational)
    raise TypeError, no_implicit_conversion(value, "Float") if value.nil? || value.is_a?(String) || value.is_a?(Symbol) || true.equal?(value) || false.equal?(value)

    Primitive.zr_convert_type(value, Float, :to_f)
  end

  # rb_to_int: an Integer, or what `to_int` makes one, where nil is a
  # value like any other.
  def to_integer(value)
    Primitive.attr! :hidden
    return value if value.is_a?(Integer)
    raise TypeError, "no implicit conversion of #{conversion_name(value)} into Integer" unless value.respond_to?(:to_int)

    converted = value.to_int
    return converted if converted.is_a?(Integer)

    raise TypeError, cant_convert_gives(value, "Integer", :to_int, converted)
  end

  def exit_status(status)
    Primitive.attr! :hidden
    return 0 if status == true
    return 1 if status == false

    # NUM2INT: a Float truncates, anything else goes through to_int, and
    # the status must fit a C int.
    Integer.send(:int_operand, status)
  end

  # The strict form: whitespace around, a sign, a `0x`, `0b`, `0o` or
  # `0d` prefix, digits with single underscores between them; nil on
  # anything else.
  def parse_integer(text, base)
    Primitive.attr! :hidden
    # rb_int_parse_cstr reads bytes, whatever the text's encoding says.
    s = text.b.strip
    sign = 1
    if s.start_with?("-", "+")
      sign = -1 if s.start_with?("-")
      s = s[1..]
    end
    # Any prefix gives the base in place of 0 or a negative one, which is
    # the base of a number without a prefix.
    if base <= 0
      base = base < -1 ? -base : 10
      if s.start_with?("0x", "0X") then base = 16; s = s[2..]
      elsif s.start_with?("0b", "0B") then base = 2; s = s[2..]
      elsif s.start_with?("0o", "0O") then base = 8; s = s[2..]
      elsif s.start_with?("0d", "0D") then base = 10; s = s[2..]
      elsif s.start_with?("0") && s.bytesize > 1 then base = 8
      end
    elsif base == 16 && s.start_with?("0x", "0X") then s = s[2..]
    elsif base == 2 && s.start_with?("0b", "0B") then s = s[2..]
    elsif base == 8 && s.start_with?("0o", "0O") then s = s[2..]
    elsif base == 10 && s.start_with?("0d", "0D") then s = s[2..]
    end
    raise ArgumentError, "invalid radix #{base}" if base == 1 || base > 36
    # A NUL is not a digit, and `strip` drops one.
    return nil if text.include?("\u0000")
    return nil if s.empty? || s.start_with?("_") || s.end_with?("_") || s.include?("__")

    n = 0
    s.each_byte do |b|
      next if b == 95

      digit = if b >= 48 && b <= 57 then b - 48
              elsif b >= 97 && b <= 122 then b - 87
              elsif b >= 65 && b <= 90 then b - 55
              else return nil
              end
      return nil if digit >= base

      n = n * base + digit
    end
    sign * n
  end
end

class NilClass
  def to_i = 0
  def to_f = 0.0
  def to_a = []
  def to_h = {}
  def &(other) = false
  def |(other) = other ? true : false
  def ^(other) = other ? true : false
  def nil? = true
end

class TrueClass
  def &(other) = other ? true : false
  def |(other) = true
  def ^(other) = other ? false : true
end

class NilClass
  def =~(other) = nil
end

class FalseClass
  def &(other) = false
  def |(other) = other ? true : false
  def ^(other) = other ? true : false
end

module Kernel
  # A program that calls eval by name links in the compiler, and eval
  # support defines this method again over that compiler. A program that
  # reaches eval any other way stops here, with a refusal.
  def eval(source, binding = nil, file = "(eval)", line = 1) = Primitive.zr_unimplemented(+"eval reached in a program built without the compiler")

  def catch(tag = Object.new, &block)
    raise LocalJumpError, +"no block given" unless block

    Primitive.zr_catch(tag, block)
  end

  def throw(tag, value = nil)
    unless Primitive.zr_catch_tag_p(tag)
      raise UncaughtThrowError.new(tag, value, +"uncaught throw %p")
    end

    Primitive.zr_throw(tag, value)
  end
end

# Commands on global variables: each assignment to a traced global runs
# its commands with the new value, the newest first, as rb_gvar_set_entry
# runs them. A command that assigns the global it watches runs no
# command again.
module Kernel
  def trace_var(*args, &block)
    raise ArgumentError, wrong_arity(args.size, 1..2) unless args.size.between?(1, 2)
    raise ArgumentError, +"tried to create Proc object without a block" if args.size == 1 && block.nil?

    name, command = args.size == 1 ? [args[0], block] : args
    return untrace_var(*args) if command.nil?

    name = Primitive.zr_gvar_resolve_m(Symbol.named(name))
    Kernel.send(:gvar_commands)[name].unshift(command)
    Primitive.zr_gvar_traced
    nil
  end

  def untrace_var(*args)
    raise ArgumentError, wrong_arity(args.size, 1..2) unless args.size.between?(1, 2)

    name, command = args
    name = Primitive.zr_gvar_resolve_m(Symbol.named(name))
    commands = Kernel.send(:gvar_commands)
    unless commands.key?(name) || Primitive.zr_gvar_defined_m(name)
      raise NameError.new("undefined global variable #{name}", name)
    end
    if command.nil?
      removed = commands[name]
      commands[name] = []
      return removed
    end
    [command] if commands[name].delete(command) { nil }
  end

  # A hook every thread's events reach, which replaces the one before.
  def set_trace_func(hook) = TracePoint.send(:trace_func, hook, nil, false, caller_locations(1, 1).first)

  # Ruby's own globals, in the order ruby lists them, then the ones the
  # program assigned or aliased, then `$1`, `$2`... for each group of the
  # caller's `$~` that matched (rb_f_global_variables).
  def global_variables
    raise Ractor::IsolationError, +"can not access global variables from non-main Ractors" if Primitive.zr_ractor_task_p_m

    names = Kernel.send(:builtin_globals) | Primitive.zr_global_variables
    match = $~
    return names if match.nil?

    names + (1...match.size).filter_map { |i| :"$#{i}" unless match.begin(i).nil? }
  end

  module_function :trace_var, :untrace_var, :set_trace_func

  class << self
    private

    def gvar_commands
      Primitive.attr! :hidden
      Primitive.zr_hidden_get(self, :__gvar_commands__) ||
        Primitive.zr_hidden_set(self, :__gvar_commands__, Hash.new { |table, name| table[name] = [] })
    end

    def builtin_globals
      Primitive.attr! :hidden
      %i[
        $? $-w $DEBUG $-d $@ $; $-F $: $-I $LOAD_PATH $" $LOADED_FEATURES $0 $PROGRAM_NAME $-p $-l $-a $& $` $' $+ $=
        $stdin $stdout $> $stderr $VERBOSE $-v $, $/ $-0 $\\ $-W $_ $~ $< $! $. $FILENAME $-i $* $$
      ]
    end

    # `$-W`: the warning level that `$VERBOSE` gives, 0 for nil, 1 for
    # false and 2 for true, as ruby's getter of `$-W` reads it.
    def warning_level
      Primitive.attr! :hidden
      $VERBOSE.nil? ? 0 : $VERBOSE ? 2 : 1
    end
    public :warning_level

    # The globals ruby refuses to assign.
    READ_ONLY_GLOBALS = %i[$! $& $` $' $+ $$ $? $* $< $FILENAME $LOAD_PATH $LOADED_FEATURES $-a $-l $-p $-W].freeze

    # A program assigns `value` to the global `name`, which it wrote as
    # `shown`. The setter that ruby hooks on that global checks the value
    # and returns the global's contents.
    def hooked_global(shown, name, value)
      Primitive.attr! :hidden
      case name
      when *READ_ONLY_GLOBALS
        raise NameError.new("#{shown} is a read-only variable", shown)
      when :$@
        raise ArgumentError, +"$! not set" if $!.nil?

        $!.send(:set_backtrace, value)
      when :$~
        raise TypeError, "wrong argument type #{conversion_name(value)} (expected MatchData)" unless value.nil? || value.is_a?(MatchData)
      when :$;
        raise TypeError, "value of #{shown} must be String or Regexp" unless value.nil? || value.is_a?(String) || value.is_a?(Regexp)

        Warning.send(:deprecated, "non-nil '#{shown}' is deprecated") unless value.nil?
      when :$,, :$\
        separator(shown, value)
      when :$/
        separator(shown, value)
        # rb_str_new_frozen: a plain frozen String, without the subclass
        # or the ivars of the one assigned.
        return value.frozen? && value.instance_of?(String) ? value : String.new(value).freeze unless value.nil?
      when :$=
        Warning.send(:deprecated, "variable $= is no longer effective; ignored")
        return false
      when :$stdout, :$stderr, :$>
        raise TypeError, String.send(:message, shown, " must have write method, ", value.class, " given") unless value.respond_to?(:write)
      when :$0
        text = String.try_convert(value)
        raise TypeError, "no implicit conversion of #{conversion_name(value)} into String" if text.nil?

        Process.setproctitle(text)
        return text.frozen? ? text : text.dup.freeze
      when :$VERBOSE
        return value ? true : value
      when :$-i
        # opt_i_set: the edit in place of ARGF.
        ARGF.inplace_mode = value
      when :$.
        # argf_lineno_setter: the line number of ARGF changes with `$.`.
        n = Integer.send(:int_operand, value)
        ARGF.send(:lineno_assigned, n)
        return n
      end
      value
    end

    # rb_mod_attr: the boolean form warns under $VERBOSE, in the
    # deprecated category.
    def obsolete_attr_flag
      Primitive.attr! :hidden
      Warning.send(:deprecated, "optional boolean argument is obsoleted") if $VERBOSE
    end

    # ignorecase_getter's warning.
    def ignorecase_read
      Primitive.attr! :hidden
      Warning.send(:deprecated, "variable $= is no longer effective")
    end

    # rb_deprecated_str_setter: a String or nil, and a warning for a
    # String.
    def separator(shown, value)
      Primitive.attr! :hidden
      raise TypeError, "value of #{shown} must be String" unless value.nil? || value.is_a?(String)

      Warning.send(:deprecated, "non-nil '#{shown}' is deprecated") unless value.nil?
    end

    # The global `name` was assigned `value`: its commands run, unless
    # they run already.
    def traced_assign(name, value)
      Primitive.attr! :hidden
      commands = gvar_commands.fetch(name, nil)
      return if commands.nil? || commands.empty?

      running = Primitive.zr_hidden_get(self, :__gvar_running__) || Primitive.zr_hidden_set(self, :__gvar_running__, {})
      return if running.key?(name)

      running[name] = true
      begin
        # A loop and not `each`, whose frame CRuby's backtrace has no row for.
        pending = commands.dup
        until pending.empty?
          command = pending.shift
          command.is_a?(String) ? TOPLEVEL_BINDING.send(:eval, command) : command.call(value)
        end
      ensure
        running.delete(name)
      end
    end
  end
end

module Kernel
  private :Integer, :String, :Array, :sleep, :warn, :catch, :throw, :loop, :exit, :abort, :at_exit, :require, :require_relative, :load
end

# A `ruby2_keywords` method keeps the keywords it took into its rest
# flagged, so a `*rest` call passes them on as keywords. On main it is
# Object's (top_ruby2_keywords).
class << self
  def ruby2_keywords(*names) = Object.send(:ruby2_keywords, *names)
  private :ruby2_keywords
end

class Module
  # rb_mod_ruby2_keywords: only a method that takes a rest and no post
  # arguments or keywords is flagged; any other one warns.
  def ruby2_keywords(*names)
    raise ArgumentError, wrong_arity(0, 1..) if names.empty?

    names.each do |name|
      kinds = instance_method(name).parameters.map(&:first)
      rest = kinds.index(:rest)
      if rest && kinds[(rest + 1)..].none?(:req) && (kinds & %i[key keyreq keyrest nokey]).empty?
        Primitive.zr_ruby2_mark_m(self, name)
      else
        warn("Skipping set of ruby2_keywords flag for #{name} (method accepts keywords or post arguments or method does not accept argument splat)", uplevel: 0)
      end
    end
    nil
  end
  private :ruby2_keywords
end

module Kernel
  # rb_f_putc: a call of $stdout's own putc, which a program may define;
  # when $stdout is the receiver, its write takes the character.
  def putc(char)
    out = $stdout
    out.equal?(self) ? IO.put_char(out, char) : out.__send__(:putc, char)
  end

  PRETTY_PRINTER = []
  private_constant :PRETTY_PRINTER

  def self.pretty_printer=(load)
    Primitive.attr! :hidden
    PRETTY_PRINTER[0] = load
  end

  # The load that pp arms, done once: pp.rb's own pp handles every call
  # after the first.
  def self.pretty_printer
    Primitive.attr! :hidden
    PRETTY_PRINTER.pop
  end

  # CRuby's prelude: the first pp requires ruby's own pp.rb, whose
  # Kernel#pp replaces this one. A program that calls pp by name, or
  # sends a computed name, includes pp.rb and arms that require. Any other
  # way to reach pp prints inspect on one line each, as `p` does, and
  # stops at a line that pp.rb would break.
  def pp(*objs)
    Primitive.attr! :ruby
    if (load = Kernel.send(:pretty_printer))
      load.call
      # `pp` is a name the core sends through the program's row, so
      # this reaches the one pp.rb wrote, as the prelude's call does.
      return pp(*objs)
    end
    # CRuby's first pp requires pp.rb, which makes pp a module function
    # from then on; before that, Kernel.pp is private.
    Kernel.send(:module_function, :pp) unless Kernel.singleton_class.method_defined?(:pp)
    objects = objs
    objects.each do |object|
      text = object.inspect
      Primitive.zr_unimplemented(+"pp of an object whose inspect is 80 columns or wider") if text.size >= 80
      puts text
    end
    objects.size <= 1 ? objects[0] : objects
  end
  # CRuby's prelude aliases pp to itself, so pp.rb's definition over it
  # warns of no redefinition.
  alias pp pp

  # rubygems' Kernel#gem, before rubygems loads. Ruby loads rubygems for
  # every program, so `gem` is always there. zr loads it at boot only for
  # a program whose files name Gem or call `gem`. A file that eval
  # support carries (prism/translation/parser calls `gem "parser"`) is
  # not one of the program's, so its call comes here. The first call
  # loads rubygems and gives it the program's gems, as the prelude does
  # (lib/zr/runtime/lib/zr/gem_manifest.rb). That file's `gem` then replaces
  # this one. The names are computed, so the core does not put rubygems
  # in every program: a program that reaches here carries it in eval
  # support.
  GEM_LOAD = [true]
  private_constant :GEM_LOAD

  def gem(gem_name, *requirements)
    raise LoadError, "cannot load such file -- rubygems" unless GEM_LOAD.pop

    %w[rubygems zr/gem_manifest].each { |feature| require feature }
    # A `gem` or `__send__(:gem)` call here reaches this method again,
    # not the new one, so the call names the new method.
    Kernel.instance_method(:gem).bind_call(self, gem_name, *requirements)
  end
  private :gem

  def Hash(value)
    return {} if value.nil? || (value.is_a?(Array) && value.empty?)

    # rb_check_hash_type: to_hash must give a Hash.
    converted = Hash.try_convert(value)
    return converted if converted

    raise TypeError, cant_convert(value, "Hash")
  end

  def display(port = $>)
    port.write(self)
    nil
  end

  # rb_obj_singleton_method: a method of the singleton class, if there is
  # one, or of a module in it. A String that is the name of no Symbol gives
  # a Method only when respond_to_missing? answers for it, and with no
  # singleton class it is the name in the error too.
  def singleton_method(name)
    names = Primitive.zr_singleton_method_names_m(self)
    unless name.is_a?(Symbol)
      text = String.try_convert(name) or raise TypeError, "#{name.inspect} is not a symbol nor a string"
      unless (name = Symbol.all_symbols.find { it.name == text })
        name = names ? text.to_sym : text
        names &&= [name]
      end
    end
    found = names && begin
      method(name)
    rescue StandardError
      nil
    end
    return found if found && names.include?(name)

    # name_err_mesg_to_str: rb_inspect, or the plain form when it raises.
    shown = begin
      Primitive.zr_obj_as_string(inspect)
    rescue Exception
      Primitive.zr_any_to_s(self)
    end
    raise NameError.new("undefined singleton method '#{name}' for '#{shown}'", name, receiver: self)
  end

  def exit!(status = false)
    Primitive.zr_exit_now(exit_status(status))
  end

  def !~(other) = !(self =~ other)

  # The same call as IO.select, which Kernel also has.
  def select(*) = IO.select(*)

  private :putc, :pp, :Hash, :exit!, :select
  # pp is Kernel's private method alone, as CRuby's prelude defines it:
  # no module function.
  module_function :putc, :Hash, :exit!, :select
end

class Module
  def set_temporary_name(name)
    if name.nil?
      Primitive.zr_mod_set_temporary_name(self, nil)
      return self
    end
    name = Primitive.zr_str_operand(name)
    raise ArgumentError, +"empty class/module name" if name.empty?
    # is_constant_path: constant names joined by `::`, maybe with a
    # leading `::`; an empty part or a trailing `::` is not one.
    parts = name.delete_prefix("::").split("::", -1)
    raise ArgumentError, +"the temporary name must not be a constant path to avoid confusion" if parts.all? { |part| constant_name?(part) }
    raise RuntimeError, +"can't change permanent name" unless Primitive.zr_mod_set_temporary_name(self, -name)

    self
  end
end

class Module
  private

  def constant_name?(part)
    Primitive.attr! :hidden
    !part.empty? && part[0].between?("A", "Z") && part.chars.all? { |c| c.between?("A", "Z") || c.between?("a", "z") || c.between?("0", "9") || c == +"_" }
  end
end

class Class
  # rb_class_clone: Object#clone of a class.
  def clone(freeze: nil) = Primitive.zr_obj_clone(self, freeze)

  def attached_object
    object = Primitive.zr_mod_attached(self)
    raise TypeError, "'#{inspect}' is not a singleton class" if object.nil?
    # A singleton class is shareable, but the object it is attached to
    # stays with the ractor that made the class.
    if !Primitive.zr_class_owned_m(self) && !Ractor.shareable?(object)
      raise Ractor::IsolationError, +"can not get an unshareable attached object from another Ractor"
    end

    object
  end
end

module Kernel
  # chomp, chop, sub and gsub on the caller's `$_`, which ruby.c defines
  # only for `ruby -n` and `ruby -p`: such a program's prelude calls
  # Kernel.line_methods, which copies them in as private methods.
  module LineMethods
    def chomp(*args) = Primitive.zr_lastline_set(LineMethods.uscore.chomp(*args))

    def chop = Primitive.zr_lastline_set(LineMethods.uscore.chop)

    def sub(*args, &block) = Primitive.zr_lastline_set(LineMethods.uscore.sub(*args, &block))

    def gsub(*args, &block) = Primitive.zr_lastline_set(LineMethods.uscore.gsub(*args, &block))

    # uscore_get: `$_`, which must be a String.
    def self.uscore
      Primitive.attr! :hidden
      line = Primitive.zr_lastline_get
      raise TypeError, "$_ value need to be String (#{line.nil? ? "nil" : line.class} given)" unless line.is_a?(String)

      line
    end
  end
  private_constant :LineMethods

  def self.line_methods
    Primitive.attr! :hidden
    %i[chomp chop sub gsub].each do |name|
      # rb_define_global_function: a private method and Kernel.name.
      define_method(name, LineMethods.instance_method(name))
      module_function name
    end
  end
end
