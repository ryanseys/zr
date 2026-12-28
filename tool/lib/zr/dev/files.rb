# frozen_string_literal: true

require "open3"
require "stringio"
require "tempfile"

module Zr
  module Dev
    # Writes a generated file in one step. The block prints into a
    # String, and the file changes only when the block completes: a
    # generator that stops leaves the old file. With `check`, nothing is
    # written, and the result is false when the file is out of date.
    # Returns true when the file is (or now is) current.
    def self.write(rel, check: false)
      io = StringIO.new
      yield io
      path = self.path(rel)
      current = File.file?(path) && File.binread(path) == io.string.b
      if check
        warn(current ? "#{rel}: current" : "#{rel}: out of date; `zr-dev gen` writes it")
        difference(path, io.string) unless current
        return current
      end

      Paths.write_atomic(path, io.string) unless current
      warn "#{current ? "kept" : "wrote"} #{rel} (#{io.string.lines.size} lines)"
      true
    end

    # The lines of a difference that a check prints. Some files hold what
    # the pinned ruby says on macOS, so CI's log is where they are read.
    DIFFERENCE_LINES = 600

    # Prints how the file at `path` differs from `text`.
    def self.difference(path, text)
      Tempfile.create("zr-gen") do |file|
        file.binmode
        file.write(text)
        file.flush
        out, = Open3.capture2("diff", "-u", File.file?(path) ? path : File::NULL, file.path)
        warn out.b.lines.first(DIFFERENCE_LINES).join
      end
    end
  end
end
