# frozen_string_literal: true

require_relative "../link"
require_relative "../../obj/elf/object_file"

module Zr
  module Native
    module Link
      # Links a static ELF binary with the target host's `cc` against its
      # static libc (musl). The result is one file with no dynamic loader.
      module Static
        # `--build-id=none`: the same objects always link to the same
        # bytes. `-no-pie`: the result does not depend on the toolchain's
        # default (Alpine's gcc makes a static PIE; musl-cross makes an
        # ET_EXEC). The stack is not executable.
        FLAGS = ["-static", "-no-pie", "-Wl,--build-id=none", "-Wl,-z,noexecstack"].freeze #: Array[String]

        # Removes code that nothing calls. Each item is in its own section.
        STRIP_FLAGS = ["-Wl,--gc-sections"].freeze #: Array[String]

        # The types of an ELF program header that names a dynamic loader,
        # and of one that the kernel ignores.
        PT_INTERP = 3
        PT_NULL = 0

        module_function

        # Returns nil, or the linker's message. zr has no Ruby linker for
        # ELF, so `linker` has only `cc` to select.
        # @rbs image: Obj::Unit
        # @rbs out: String
        # @rbs work: String
        # @rbs objects: Array[String]
        # @rbs strip: bool
        # @rbs linker: String
        # @rbs target: Target
        # @rbs link: Array[String]
        # @rbs embeds: Array[Obj::MachO::Relink]
        # @rbs return: String?
        def link(image, out, work:, objects:, strip:, linker:, target:, link: [], embeds: [])
          return "an ELF binary cannot embed a Mach-O bundle" unless embeds.empty?
          return "ZR_LINKER=ruby: zr has no linker of its own for an ELF binary. Set ZR_LINKER=auto or cc" if linker == "ruby"

          obj = File.join(work, "unit.o")
          File.binwrite(obj, Obj::Elf::ObjectFile.write(image, arch: target.arch))
          why = Link.run(objects + [obj], out, flags: FLAGS + Toolchain.elf_linker_flags(target) + (strip ? STRIP_FLAGS : []) + link, target: target)
          drop_loader(out) unless why
          why
        end

        # Removes the dynamic loader from the program headers of the ELF
        # file at `path`. musl's wrapper (`musl-gcc`) names musl's loader in
        # each link, also a static one. GNU ld leaves it out of a static
        # binary, but lld and mold before 2.40 write it. The kernel then
        # starts the loader, and it crashes: the binary has nothing for it
        # to load. `--no-dynamic-linker` does the same in the link, but
        # gold refuses it.
        #: (String path) -> void
        def drop_loader(path)
          File.open(path, "r+b") do |file|
            # e_phoff, then e_phentsize and e_phnum (the ELF-64 header).
            first, size, count = file.read(64).to_s.unpack("@32Q<@54S<2") #: [Integer, Integer, Integer]
            count.times do |i|
              at = first + (i * size)
              file.pwrite([PT_NULL].pack("L<"), at) if file.pread(4, at).unpack1("L<") == PT_INTERP
            end
          end
        end

        # The byte ranges of a linked binary that do not depend on the
        # inputs: none, because the link writes no build ID.
        #: (String _bytes) -> Array[Range[Integer]]
        def stamps(_bytes) = []
      end
    end
  end
end
