# frozen_string_literal: true

require_relative "program_settings"

module Zr
  module Test
    # One program test: a plain Ruby file and the files beside it that say
    # what `ruby` does with it. The names are spinel's, so a spinel test
    # directory runs as it is:
    #
    #   foo.rb                the program
    #   foo.rb.expected       its stdout
    #   foo.rb.err.expected   its stderr; no file means none
    #   foo.rb.args           its arguments, separated by white space
    #   foo.rb.stdin          its stdin; no file means /dev/null
    #
    # and zr's, in the same style:
    #
    #   foo.rb.files/          files that the run directory holds (fixtures)
    #   foo.rb.<recording>.expected      stdout on that platform, when it
    #   foo.rb.<recording>.err.expected  differs; and stderr. A recording
    #                                    is `macos`, `wasi`, or on Linux
    #                                    the libc's (`linux-gnu`,
    #                                    `linux-musl`; Runner#recording)
    #
    # The rest (its status, its environment, what it needs) is in comments
    # at the end of the program (ProgramSettings).
    #
    # `root` is the directory that the program runs in; `rel` is the
    # program's path below it, as the command line gives it. A run copies
    # the program and its files into a new directory, so no run sees what
    # another wrote.
    Case = Data.define(:root, :rel) do
      # The programs below `dir` (a directory or one program) that have an
      # expected output, or with `every` all of them, as Cases whose root is
      # `root`. The files that a program's run directory holds
      # (foo.rb.files/) are no programs.
      def self.under(dir, root, every: false, shallow: false)
        paths = File.file?(dir) ? [dir] : Dir[File.join(dir, shallow ? "*.rb" : "**/*.rb")].sort.reject { |path| path.include?(".rb.files/") }
        paths.filter_map do |path|
          new(root, File.expand_path(path).delete_prefix(File.join(File.expand_path(root), ""))) if every || File.file?("#{path}.expected")
        end
      end

      def path = File.join(root, rel)

      def beside(suffix) = "#{path}.#{suffix}"

      def read(suffix) = File.file?(beside(suffix)) ? File.binread(beside(suffix)) : nil

      def source = File.binread(path)

      # The stdout of the first of `recordings` that has one
      # (Runner#recordings), else the default.
      def stdout(recordings) = recorded(recordings, "expected") || read("expected")

      # The stderr of the first of `recordings` that has one, else the
      # default; no file means none.
      def stderr(recordings = nil) = recorded(recordings, "err.expected") || read("err.expected") || +"".b

      def recorded(recordings, suffix)
        Array(recordings).each do |name|
          text = read("#{name}.#{suffix}")
          return text if text
        end
        nil
      end

      # `[code, signal]`: a process that a signal stopped has no code.
      def status
        signal = setting("signal").first
        signal ? [nil, Integer(signal)] : [Integer(setting("exit").first || 0), nil]
      end

      def args = read("args")&.split || []

      def stdin = read("stdin")

      def env = pairs("env")

      def needs = setting("needs")

      def ruby_options = setting("ruby")

      def limits = pairs("limits").to_h { |name, value| [name.to_sym, Integer(value)] }

      # The directory of files that the run directory holds, or nil.
      def files = File.directory?(beside("files")) ? beside("files") : nil

      # The files that the run directory holds, as `[name, bytes]` in name
      # order, a symbolic link as `-> target`.
      def fixture_parts
        dir = files or return []
        Dir.glob("**/*", File::FNM_DOTMATCH, base: dir).sort.filter_map do |name|
          path = File.join(dir, name)
          next if File.basename(name) == "." || (File.directory?(path) && !File.symlink?(path))

          [name, File.symlink?(path) ? "-> #{File.readlink(path)}" : File.binread(path)]
        end
      end

      private

      def setting(name) = ProgramSettings.of(path).fetch(name, [])

      def pairs(name) = setting(name).to_h { |word| word.split("=", 2) }
    end
  end
end
