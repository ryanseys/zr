# frozen_string_literal: true

require "fiddle"

module Zr
  module Dev
    # The functions that a program enters, in the order of their first
    # entry, from a run of the program under ptrace (x86-64 Linux only).
    #
    # The first byte of each function becomes a breakpoint. When the
    # program stops at one, the byte goes back and the program goes on from
    # there. So each function stops the program one time, and the rest of
    # the run is at full speed.
    class Entered
      # The requests of ptrace, from <sys/ptrace.h>.
      TRACEME = 0
      CONT = 7
      GETREGS = 12
      SETREGS = 13

      # struct user_regs_struct, from <sys/user.h>: its size, and where rip is.
      REGISTERS = 27 * 8
      RIP = 16 * 8

      # int3, and the signal that it raises.
      BREAKPOINT = 0xCC
      TRAP = Signal.list.fetch("TRAP")

      # Runs `binary` from the root of the checkout, with nothing on its
      # standard input. `functions` is `symbols` of the binary or a part of
      # it. Returns the names of the functions that ran.
      def self.names(binary, functions = symbols(binary)) = new(binary, functions).run

      # The functions of an ELF file, as `nm` lists them: address to name.
      # In an object file, each address is an offset in its own section, so
      # only `symbol_names` has all of them.
      def self.symbols(path) = rows(path).to_h { |address, name| [address, name] }

      # The names of the functions of an ELF file, in the order of its
      # symbol table.
      def self.symbol_names(path) = rows(path).map(&:last)

      def self.rows(path)
        lines = IO.popen(["nm", "-p", path], &:readlines)
        Dev.fail!("nm #{path} failed") unless $?.success?
        lines.filter_map do |line|
          address, type, name = line.split
          [address.hex, name] if name && type.casecmp?("t")
        end
      end
      private_class_method :rows

      def initialize(binary, functions)
        @binary = binary
        @functions = functions
        libc = Fiddle.dlopen(nil)
        long = Fiddle::TYPE_LONG
        @ptrace = Fiddle::Function.new(libc["ptrace"], [long, long, long, Fiddle::TYPE_VOIDP], long)
        @waitpid = Fiddle::Function.new(libc["waitpid"], [Fiddle::TYPE_INT, Fiddle::TYPE_VOIDP, Fiddle::TYPE_INT], Fiddle::TYPE_INT)
      end

      def run
        pid = fork do
          @ptrace.call(TRACEME, 0, 0, nil)
          exec(@binary, in: File::NULL, out: File::NULL, err: File::NULL, chdir: ROOT)
        end
        wait(pid)
        File.open("/proc/#{pid}/mem", "r+b") { |memory| trace(pid, memory) }
      end

      private

      # Waits for `pid` to stop, and returns the signal that stopped it, or
      # nil when the process ended.
      def wait(pid)
        status = [0].pack("L")
        Dev.fail!("waitpid failed") if @waitpid.call(pid, status, 0).negative?
        word = status.unpack1("L")
        (word >> 8) & 0xff if word & 0xff == 0x7f
      end

      def trace(pid, memory)
        low, high = @functions.keys.minmax
        was = memory.pread(high - low + 1, low)
        now = was.dup
        @functions.each_key { |address| now.setbyte(address - low, BREAKPOINT) }
        memory.pwrite(now, low)
        seen = [] #: Array[String]
        signal = 0
        loop do
          @ptrace.call(CONT, pid, 0, signal)
          signal = wait(pid) or return seen
          next unless signal == TRAP && (address = stopped_at(pid))

          seen << @functions.fetch(address)
          memory.pwrite(was.byteslice(address - low, 1), address)
          signal = 0
        end
      end

      # The function whose breakpoint stopped the program. The program goes
      # on at its first byte, not after it. nil for any other trap.
      def stopped_at(pid)
        registers = "\0".b * REGISTERS
        @ptrace.call(GETREGS, pid, 0, registers)
        address = registers.byteslice(RIP, 8).unpack1("Q") - 1
        return unless @functions.key?(address)

        registers[RIP, 8] = [address].pack("Q")
        @ptrace.call(SETREGS, pid, 0, registers)
        address
      end
    end
  end
end
