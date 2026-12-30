# Changelog

All notable changes to zr are in this file. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and zr uses
[Semantic Versioning](https://semver.org). Before 1.0, a minor version
can change the command line or the environment variables.

## [Unreleased]

### Changed

- The first build on Linux no longer compiles the C extension of each
  gem that ruby installs (68 s on 4 cores). zr compiles the C of a gem
  at the first program that requires it, and its files at the same time.
- With `--disable-gems`, the report of a script that does not parse takes
  0.7 s to build in place of 7.7 s: it carries no syntax_suggest, as in
  ruby.
- A build keeps the code of each file that uses a refinement, and of
  each file that requires one. zr compiled these files again in every
  build. A program that loads the debug gem now compiles in 20 s in place
  of 61 s, when an earlier build compiled its libraries.
- The pinned ruby is 4.1.0, the release, in place of 4.1.0-preview1. A
  program that zr compiles gives the output of ruby 4.1.0, and the
  standard library that zr carries is the one of that release, with
  Prism 2.3.0, RBS 4.4.0, BigDecimal 4.1.4 and Fiddle 1.1.9.
- Each change of behaviour between the two is in zr's core library, in
  the ports of the C extensions and in the compiler. Among them are the
  new syntax error report, the class names in method labels
  (`Class#dup`), the errors for a class that another Ractor made, the
  conversions that `eval` and `Process.spawn` make of their arguments,
  and the count of digits that `rb_int_parse_cstr` gives for a number
  that starts with zeros.
- An unwind out of `rb_thread_call_with_gvl`'s function (an exception, a
  throw) leaves the C that runs without the GVL, as in ruby. zr dropped
  it, so a `throw` out of an ffi callback of a `blocking: true` function
  was lost.
- A program starts in about half the time and with about half the memory:
  the runtime's object has the functions and the data that a start uses
  first, and the core library does less work before the program runs.
- An object keeps up to 30 instance variables in its own cell, and its
  header has the number of its shape, as in ruby. A program with many
  objects uses less memory, and reads and writes instance variables
  faster.
- The members of a Struct and of a Data object are in the object too, and
  a `new` that runs no code of the program makes the object with one
  call. Such objects take less memory, and `new`, the readers, the
  writers, `==` and `hash` are faster.
- A `case` with classes in its `when` lists remembers the arm of up to 512
  classes, in place of 32.
- An Integer past 62 bits has its 64-bit words in the object, where it was
  an Array of 30-bit numbers, and the runtime's own code works on them. All
  arithmetic with long Integers is several times faster, with `**`, `pow`,
  `gcd`, `digits`, `to_s`, `to_i` and a Float operand, and uses less memory.
- zr compiles the library files of a program at the same time on all
  CPUs, and the functions of a large file too. The first build of a program
  with many libraries takes less than half the time on four CPUs.
- Code that runs one time, such as the top level of a file and the body of
  a class, only calls the runtime. A small program has a quarter less
  machine code and compiles in two thirds of the time.
- On Linux, zr links with lld when it is installed (mold already), and
  keeps the list of the C API's names between builds. With lld, a small
  program builds in half the time, and one with `eval` in a third.
- An Array or Hash literal of numbers, symbols and Strings is a table in
  the binary, and one call makes the object from it. It was code for each
  element. A file with a very long literal compiles in less than a second,
  where it took minutes, and the binary is smaller.
- `"a#{b}c"` makes its String with one allocation of the right size, and
  its literal parts are no objects of their own.
- Allocation and collection take less time. A new object takes the next
  cell of a run of free ones, and the sweep of a collection reads only the
  dead cells that own memory of their own. A program that makes many
  objects takes up to 40% less CPU time.
- The runtime's own functions keep their slow paths (an error, a full
  arena, an Array that must grow) out of the way of the common path.
- A method call takes less time. A call site compares one word to know
  that its method is still the right one, because a change of a method
  empties the caches. A call with up to four arguments passes them in
  registers, whatever kind of method it finds. A method that calls nothing
  writes no frame record, and any other one writes only what the path that
  runs needs.
- `<<`, `push`, `pop`, `shift`, `empty?`, `[]` and `[]=` of an Array, and
  `getbyte` and `setbyte` of a String, run at the call site, with no call
  in the common case.
- A long String or Array that grows can stay at its place in memory, so
  its bytes are not copied each time. `<<` onto a String scans only the
  bytes that it adds.
- Loops and arithmetic take less time. zr makes a copy of the fast paths
  through a method in which a test that passed is not done again: whether
  a value is a small Integer, whether an operator is redefined, which
  class an object has. A loop tests before it starts what its iterations
  need. The native backends give values that move into each other one
  register, and order the blocks so that the common path has few jumps.
- Float code takes less than half the time. The result of an operator is a
  plain double until something needs it as an object, and so are the
  locals of a method that hold such results.
- A method of the core whose work needs no code of the program does it in
  the runtime's own loops: `sum`, `max`, `min`, `index`, `include?`,
  `count`, `delete`, `inject(:+)`, `join`, `+`, `concat`, `zip` and
  `flat_map` on an Array of numbers and Strings; `tr`, `delete`, `squeeze`,
  `count`, `upcase` and their like on ASCII text; `pack` and `unpack`; and
  `format`. They take from a tenth to a half of the time.
- The core library has the runtime's small functions in its own code, in
  place of a call. `block_given?` is a test of one word.
- A String of more than 215 bytes shares its bytes with a frozen copy, with
  a `dup` and with a cut that goes to its end, until one of them changes, as
  in ruby. A match keeps such a text without a copy. A parser that takes a
  long text apart from the front uses memory for the text once.
- A match of a Regexp is one small object, and the next match of the method
  uses it again unless the program has kept it. `=~`, `match`, `match?`,
  `$~` and `$1`, `sub`, `gsub`, `scan`, `split`, `partition`, `index` and
  `start_with?` search in the runtime's own loops, in every encoding. They
  take from a tenth to a half of the time.
- `String#[]`, `[]=`, `slice!`, `insert`, `strip`, `chomp`, `chop`,
  `delete_prefix`, `lines`, `chars`, `bytes`, `codepoints` and their like
  work in the runtime too, with every kind of index.
- zr's port of StringScanner, which runs where no C of strscan is linked,
  keeps its state in one object. A scan takes a tenth to two thirds of the
  time that ruby's takes.
- A literal that is one object, such as `/re/`, `1..10`, `2.5e300` or a
  frozen String, is read from one word at its place in the program.
- Small reads and writes of a file take less than half the time: what each
  of them needs is in the cell of the `File` object.
- A Hash of up to eight pairs is one object with its pairs in it, and a
  larger one has its pairs and a small index in one block of memory. A Hash
  of one to three pairs takes a third of the memory that it took, and a
  larger one two thirds.
- A place in the program that names its key, such as `h[:name]` or
  `h["name"]`, remembers where it found the key last.
- `each`, `map`, `select`, `merge`, `dig`, `tally`, `transform_keys` and the
  other walks of a Hash, and the operations of a Set, run in the runtime's
  own loops, and a lookup or a store makes one search. Over 138 uses of a
  Hash or a Set they take 0.42 of the time that they took.
- `uniq`, `|`, `&`, `-`, `union`, `difference` and `intersect?` of an Array
  compare the elements in the runtime's own loops too, and take from 0.15 to
  0.65 of the time.
- A call of a method with optional parameters passes its arguments in
  registers too. The small methods of the core, such as `size`, `empty?`,
  `key?`, `fetch`, `to_s`, `to_sym`, `hash`, `abs` and `nan?`, are Ruby with
  the runtime's code in it, and write no frame record. A Symbol's `to_s` and
  `size` read a String that is in the binary.
- `[a, b].max`, `min`, `hash` and `include?(x)` make no Array.
- `round`, `floor`, `ceil` and `truncate` of a Float or an Integer,
  `Float("1.5")`, `Integer("12")`, `to_f`, `Data#with`, `center`, `ljust`,
  `rjust`, `casecmp`, the questions that a Range answers about a value, and
  Random's generator run in the runtime's own code. They take from a twentieth
  to a half of the time.
- A call of a Math function, and a Float to a power, makes no Float object
  for the numbers or for the result. `Math.log` takes a quarter of the time,
  and `gamma` and `log10` less than half.
- `Integer.sqrt`, `Integer#round` with digits, `Float#step`, and the sums and
  the products of Rational and Complex numbers are faster. The root of a
  6,000-bit Integer takes a sixth of the time.
- Doubles stay in float registers between operations, on x86_64 and arm64.
  They were in integer registers and moved over for each one. A processor's
  rotate instruction makes a Float's word from a double and reads it. The
  numeric benchmarks that run longest take 12% to 28% less time on x86_64.
- `Float#to_s` takes a third of the time, and `round`, `floor` and `ceil` to
  15 to 18 places a twentieth or less. `to_f` and `Float()` read a number of
  20 to 60 digits without C's `strtod`, in a fifth of the time.
- A division or a remainder by a constant is a multiplication in the machine
  code.

### Fixed

- A Complex to a power above 62 bits gives ruby's result and its warning. It
  never ended. Powers of a Complex on an axis or a diagonal keep to them.
- `Math.sqrt` takes a Complex, and `Math.log1p` of an Integer above 1024 bits
  is a number. The first raised a RangeError, and the other gave Infinity.
- On x86_64, `Float#step`, a step through a Range of floats, and
  `Math.log` of an Integer above 1024 bits give ruby's last digit. They
  rounded once, as ruby does on arm64, where ruby on x86_64 rounds twice.
- `zr` compiles a program that nests more than about 500 deep: `if`,
  `case`, blocks, parentheses, arrays. It ran out of stack and ended with
  an internal error. Now it starts again with a larger stack.
- A magic comment that names no encoding, or one that ruby cannot read
  (`# encoding: utf-16le`), gives ruby's error, in the program and in a
  file that it requires. `zr` ended with an internal error.
- A name that starts with `~` is a home directory only where ruby takes it
  for one. `zr '~a.rb'` ended with an internal error, and
  `eval(code, nil, "~a.rb")` raised ArgumentError. `-I ~nobody` ends with
  ruby's message, and `-I lib -C dir` finds `lib` from the directory before
  the `-C`.
- `require "./digest/md5"` finds only a file there. It found zr's own
  digest/md5.
- `zr build -o /dev/null` writes into the device, and `-o` with a pipe or
  `/dev/stdout` into that. Run by root, it put the binary in the place of
  the device. `-o` with the program's own name is an error; it replaced
  the program.
- `zr gems FILE` prints the syntax error of a file that does not parse. It
  ended with an internal error.
- An `eval` does not ask for the working directory. On macOS that takes a
  free file descriptor, so an `eval` raised Errno::EMFILE when the program
  had none left.
- `casecmp`, `casecmp?`, `succ`, `crypt`, `scrub`, `upcase`, `downcase`,
  `swapcase` and `capitalize` give ruby's result or ruby's error for text
  in each encoding, and for text with broken characters.
- `Pathname`, `File.join`, `File.extname`, `File.expand_path`,
  `File.realpath`, `ENV` and `ARGV` take names whose bytes are no text in
  their encoding. Some raised ArgumentError.
- The C functions `rb_reg_new`, `rb_exc_new`, `rb_str_subseq`,
  `rb_str_modify_expand`, `rb_ary_subseq`, `rb_ary_resize` and
  `rb_hash_new_capa` check their lengths. A negative one could read past
  the text. `rb_integer_pack` and `rb_integer_unpack` check the format, and
  pack a negative power of 256 in two's complement. `rb_str_to_inum` and
  `rb_cstr_to_inum` read the number's prefix for the bases 0 and below.
- `Date.valid_civil?`, `Date.valid_ordinal?` and `Date.valid_commercial?`
  take a start of the Gregorian calendar outside the years of the reform
  as ruby does.
- `Enumerator::Lazy#each_with_index` with a block runs at once.
- A key or a member whose own `inspect` or `eql?` clears its Hash or Set,
  or takes itself out, no longer crashes `inspect`, `==`, `eql?`, `<=` or
  `&`, and they show no other object in the place of a value.
- `keys`, `values` and `each` of an `ObjectSpace::WeakMap` no longer crash
  when the collector takes a pair out inside the call. A copy of a WeakMap
  or a WeakKeyMap is empty, as in ruby, and `WeakKeyMap#getkey` looks its
  key up by the hash. It asked every key.
- A wrong option to `File.open` or `IO.popen` raises before the file opens
  or the command starts. `File.open` with mode `w` had emptied the file by
  then, `IO.popen` had started the command, and both left a descriptor
  open for good.
- The collector closes the descriptor of a `Dir`, and both ends of an
  `IO.popen` with mode `r+`, that the program dropped. After a
  `close_read` of such a stream it closed a number that could belong to
  another file by then.
- A `dup` or a `clone` of a File that the program drops takes only its own
  descriptor with it. The collector closed the first File's too, and later
  reads raised Errno::EBADF.
- A pipe, a `dup`, a socket, a pseudo-terminal, a child process or a list
  of a directory that finds no free descriptor collects and tries once
  more, as an open does. A `blocking: true` ffi function of a program with
  threads wrote a byte to the standard input in that case.
- `File.open` of a FIFO with `File::NONBLOCK` returns at once in a program
  with threads too. It waited until the other end opened.
- `internal_encoding: nil` and the `-` of `r:utf-8:-` ask for no
  conversion when `Encoding.default_internal` is set too.
- `zr build --target aarch64-linux-gnu` on an x86-64 Linux host links when
  mold or lld is installed too. A cross gcc takes them only under a name
  with its own prefix, so the link failed.
- A file that is loaded at run time compiles the library of an `autoload`
  when the constant is first read. It compiled all of them as the file
  loaded, which could take minutes.
- The names that `English` gives the last match, such as
  `$LAST_MATCH_INFO`, work in a file that is loaded at run time and
  requires `English` itself. They were nil.
- A file that converts as it is read, such as `r:UTF-16LE:UTF-8`, reads
  again after its end, and `gets`, `readlines` and `each_line` with a limit
  end with it. Each of them looped for ever.
- `File#truncate` writes what waits before it cuts, so the bytes no longer
  land after the cut. `sysseek` leaves them waiting. A `seek` that fails
  leaves the position where it was. It lost the bytes read ahead.
- A `dup` or a `clone` of a File goes on where the first one is. It started
  after the bytes read ahead, and what the first one had not written yet
  came after the copy's bytes.
- `getbyte`, `readbyte` and `each_byte` of an IO are 12 times faster. They
  made a system call for each byte.
- A write to a listening socket raises at once, and so does a read of one
  that `TCPServer.for_fd` or `IO.for_fd` made. They waited for ever.
- `write_nonblock` and `IO.select` find that an `IO.popen` with mode `r+`
  takes a write. The first said each time that the write would block.
- C API: `rb_exc_raise` of an object that is no exception and
  `rb_must_asciicompat` of one that is no text raise a TypeError. They
  crashed.
- C API: `rb_get_kwargs` takes the options out of a frozen Hash too,
  `rb_enc_raise` and `rb_enc_sprintf` refuse UTF-16, and a text in
  another encoding, or C's own bytes, keep each character in a formatted
  text (`rb_sprintf`, `rb_str_catf`), which had a `?` for it. On macOS,
  where strscan's own C runs in a program, a scan with frozen options
  raised a FrozenError.
- `class M::B`, `module M::B` and `M.const_get(:B)` find the constant again
  after its autoload ran. They crashed when that file gave `M` many
  constants. A class or a module body also gives ruby's warning for a
  deprecated constant and its error for a private one, and names the place
  of a constant that is no class.
- C API: `TYPE`, `rb_type` and `Check_Type` see an IO, a Range, a Rational
  and a Complex as ruby does (`T_FILE`, `T_STRUCT`, `T_RATIONAL`,
  `T_COMPLEX`). They were all `T_OBJECT`.
- C API: about 120 functions that take any value give ruby's result, error
  and text for odd ones too: a name in UTF-16, a Float that no Integer
  type holds, an object whose `to_str` gives nil. New are
  `rb_check_symbol`, `rb_check_id_cstr`, `rb_class_path`,
  `rb_const_get_from`, `rb_fix2ushort`, `rb_time_num_new`,
  `rb_time_timespec_interval` and `rb_timespec_now`.
- C API: the error that `rb_protect` caught stays in `$!` and
  `rb_errinfo` until a rescue takes one or C clears it, and the next error
  has it as its cause.
- C API: zr has 287 functions more, and no longer refuses a gem that calls
  one, such as sqlite3, oj, extralite, rmagick or datadog. They are for
  finalizers, attributes, class variables, constants, procs called with
  keywords, Sets, Complex and random numbers, streams and descriptors, and
  global variables that C reads and writes, with a hook or not.
- Keywords that an `each` yields, as in `yield(*list, **options)`, reach
  `find`, `map`, `select` and the other methods of Enumerable as one Hash,
  as in ruby. The program crashed, or lost them. It crashed as well when
  Ruby code yielded keywords to a block of a C extension, and when C passed
  `RB_PASS_KEYWORDS` with a last argument that is no Hash.
- A lambda given to `find`, `group_by`, `select`, `zip`, `to_h` and others
  takes several yielded values as a plain block does, where ruby's C does
  that. It raised ArgumentError.
- An error that the block of `trace_var` raises for `$stdout`, `$stderr`,
  `$VERBOSE` and other variables of the core ends the assignment. It was
  lost.
- A Complex with a zero of either sign, an infinity or an exact part gives
  ruby's result for `+`, `-`, `*`, `/`, `**` and `polar`, also with a real
  number on the left, and so does a Rational to a Complex power.
- `Data#initialize` takes the members as a Hash argument too, as
  `super(hash)` gives them. It raised ArgumentError.
- `Array#delete` takes linear time, and gives a nil that it finds in place
  of the block's value. `Array#<=>` of an Array that contains itself goes
  on until it meets the same pair again.
- An object whose `to_str` comes from `method_missing`, such as a
  SimpleDelegator, is a name for `send`, `instance_variable_get`,
  `define_method` and the other methods that take one. They raised
  TypeError.
- `ruby2_keywords` works in the code that zr's interpreter runs (`eval` in a
  WebAssembly program, and `--eval-mode walk`). It did nothing there.
- `refine` takes a class with a `hash` or `eql?` of its own that raises, and
  gives no class an object id.
- Where the locale is not UTF-8 (`LC_ALL=C`, or no `LANG` at all),
  `inspect` escapes each character that is not ASCII. It did so only after
  the program set an encoding.
- The texts that the core library makes are in ruby's encoding: what
  `inspect` and `to_s` give for an object, an error's message, the names of
  signals and of the version constants.
- `Marshal.dump` and a Ractor refuse an object of a C extension that has
  no method to dump it. Marshal wrote an object with no contents.
- `Dir#scan` works for `Dir.for_fd` and after a `Dir.chdir`. It raised a
  NoMethodError for the first, and gave no types after the second.
- A copy of a Mutex or a Monitor is a free lock of its own. The copy of a
  locked one stayed locked.
- `public_send` and `Method#call` reach the core methods that use a class of
  the core library's own, such as `File.public_send(:fnmatch, "{a,b}", "b",
  File::FNM_EXTGLOB)`. They raised a NameError for that class.
- A WebAssembly program whose objects need more than 4 GiB together gets a
  NoMemoryError. The address wrapped, and new objects lay over the
  program's data.
- A signal's command, a finalizer, `Thread#raise`, `Timeout` and the other
  threads wait while zr compiles an `eval`; the compile of a long file has
  a pause for them after each function. In the middle of a compile, a
  command with an `eval` of its own could raise ThreadError, and `split`,
  `join` and `gets` of another thread did not use the program's `$;`, `$,`
  and `$/`.
- `ObjectSpace.each_object` shows no object that zr's eval compiler makes,
  and none of the runtime's own tables of finalizers, weak maps, globals
  and refinements. A program that changed all Arrays or Hashes that it
  found there could crash.
- A signal's command and a finalizer do not end the turn of the thread
  that runs them. A thread that sent signals faster than their command ran
  got the next turn after each command, so the main thread had almost no
  time for its own work, and the program did not go on.
- With `ZR_THREADS=green`, C calls of several threads that wait for each
  other end. They could hang, because a call waited for the end of another.
- A program that starts with stdin, stdout or stderr closed, or open the
  wrong way (such as a stdout that only reads), runs as in ruby. It ended
  with an ArgumentError or a NameError before its first line.
- On Linux, the first `eval` of a program works when no file descriptor is
  free, after `Dir.chroot` and after the program gave up root. It raised
  NotImplementedError or an Errno error, and so did each `eval` after it.
  In a binary that lost its symbol table to `strip`, `eval` raises a
  RuntimeError that says so.
- When `$stdout` or `$stderr` cannot take the bytes that wait in it,
  `spawn`, `system`, backticks and `IO.popen` raise its error and start no
  child, as `fork` does and as in ruby.
- A String operation reads no freed memory when code of the program runs
  in the middle of it and changes the text: `gsub` with a String as the
  replacement while another thread or a signal's command runs, and a search
  or `s[/re/] = x` that calls the program's `Warning.warn`.
- `"a" * (2**63 - 1)` raises NoMemoryError. It ended the program.
- `rb_str_cat` can append a part of the String that it changes. A negative
  length raises ArgumentError there and in `rb_str_resize`, as in ruby.
- `rb_io_stdio_file` gives `fdopen` a mode text that ends. It read the bytes
  behind the text too.
- `Math`'s functions, float steps and `fdiv` raise TypeError when a
  number's `to_f` gives no Float. `Math.asinh` and some others crashed.
- The core's methods work as before when a program replaces `Class#new`,
  `Integer#to_f` or `Symbol#to_s`: ruby's C makes an object, a Float and a
  text with no send. Some crashed, and `Struct.new` and `eval` failed.
- A kept block that breaks in a `define_method` method raises
  LocalJumpError. It ended the program. A `break` works in a block that
  a lambda or a Proc gets with `call`: `->(&b) { b.call }.call { break 1 }`
  is 1, and it raised LocalJumpError.
- `Integer#upto` and `downto` take no step when a stop past the fixnums is
  behind the start, such as in `(2**62 - 1).upto(-2**70) { }`. It did not end.
- `Enumerator::Chain.allocate.each { }` raises ArgumentError, and `clear`
  and `not!` of a freed `IO::Buffer` do nothing. They crashed, as did any
  use of what `scanner.send(:string=, text)` gave.
- `zr build` no longer ends with "TypeError: instance of IO needed" when
  another build removes an old pack of the code cache at the same time.
- zr no longer ends with an internal error for a program that is not in
  UTF-8, such as one with `# encoding: euc-jp`, for a file, an option or an
  entry of PATH with a name that is not, for an empty HOME, and for a program
  with `autoload :A, "a\0b"`, `require "~nobody/a"` or `gem "a", "/"`. These
  three calls raise ruby's error when they run.
- `eval`, `load` and `require` take a file name that is not UTF-8. They raised
  ArgumentError.
- `zr -ne` prints the SyntaxError of its code when there is no line to read.
  It printed nothing, with exit status 0.
- `require_relative "~/a"` reads a file of the directory `~` beside the
  program, as in ruby, and not of the user's home.
- `MatchData#string` of a MatchData that `allocate` made crashed. It raises
  TypeError, as in ruby.
- A keyword's default value that called its own method again, with other
  keywords, made the first call read wrong memory for the keywords after it.
  Parameters bind in ruby's order now: the keywords and the block are
  checked, what the call gave is bound, the defaults run, and a parameter
  such as `(a, b)` is taken apart at last. So a default or a `to_ary` cannot
  change what the call gave.
- `delete` and `except` of an empty Hash, and each lookup in an empty Set,
  ask the key for its `hash`. `merge` with a block, `transform_keys` with a
  Hash and `<=` look each key up once, and the block of `merge` gets the key
  that the receiver has. `assoc` of a Hash that ruby keeps in an st_table
  looks the key up by its hash, and answers with the key that it was given.
  ObjectSpace.dump tells the two kinds of table apart as ruby does.
- A keyword rest that is a copy of a lone `**h` keeps the instance variables
  of `h`.
- The copy of a Set whose class has an `initialize_copy` that does not call
  `super` is empty. It shared its members with the original.
- `"-0x10".to_f` is -16.0, since a hexadecimal text with a sign is read as
  C's `strtod` reads it. `floor`, `ceil` and `truncate` of an infinity or a
  NaN raise FloatDomainError for 15 to 17 digits too, and `1.5.ceil(-2**31)`
  raises ArgumentError. It ran for minutes.
- `Float(r)` and the functions of Math take a Rational as the quotient of its
  numerator and its denominator, each made a Float first.
- `Method#original_name` and `inspect` of a core method with two names say
  what ruby says: `append` is an alias of `push`, and `detect` is no alias of
  `find`.
- `split` with a Regexp and `s[/re/] = v` set `$~`. The MatchData that a
  block of `scan` or `gsub` got stays as it is after the call.
- `sub` and `gsub` with a String as the pattern give the block that String,
  and `$~.string` is of class String then. `gsub!` of a frozen String raises
  FrozenError first, and `sub!` after it has looked at its arguments.
- `m[2**40]` on a MatchData raises RangeError, and so does `m[2**70]`.
  `Regexp.last_match(nil)` raises TypeError when there is a match.
- An index that is a Range converts both of its ends before it looks at
  them, in `String#[]`, `byteslice`, `values_at`, `Integer#[]`, `clamp` and
  `rand`. An object with `begin`, `end` and `exclude_end?` acts as a Range
  there where it does in ruby. A collection while such an object answered
  could free the first of its ends.
- `strip`, `chomp`, `delete`, `count`, `squeeze`, `chop`, `lines` and
  `StringScanner` give ruby's answers for text with broken bytes, and their
  errors have the encoding that ruby gives them.
- A Range literal whose ends do not fit into 62 bits is the same object each
  time. A Hash literal whose value nothing uses calls no `hash` of its keys.
- `setbyte` on a String that `IO::Buffer.for` has locked raises, as in ruby.
- A match of a Regexp that finds no memory for its stack raises
  NoMemoryError. zr aborted the program. A program that rescued an error for
  lack of memory runs a collection of all its objects before zr ends it.
- `system` and `spawn` with an option that needs a fork (`uid:`, `gid:`,
  `umask:`, a resource limit) give ruby's answer for a command that could
  not start, also when a signal arrives at that moment. `system` could
  give false in place of nil, and `spawn` a pid in place of an error.
- A signal that arrives while the main thread runs with the signal's
  exception masked (`Thread.handle_interrupt`) is raised where the mask
  ends. The exception was lost until the thread's next wait, so a process
  that got SIGHUP there went on.
- C that calls `xfree`, `errno` or `rb_nativethread_lock_lock` on a
  thread that ended, or on one that C started, no longer damages the
  thread that holds the GVL. The ffi gem frees each thread's errno that
  way, so a program with its C, whose threads ended while other threads
  ran C, crashed in a collection or lost an object.
- `ruby_native_thread_p` and `ruby_thread_has_gvl_p` give 0 on a thread
  that C started, and `rb_thread_call_with_gvl` ends the process there with
  ruby's message. Such a thread's ffi callback runs on a Ruby thread, as
  the ffi gem's dispatcher runs it; it ran at once, beside the thread that
  held the GVL.
- A C function that `rb_ensure`, `rb_protect`, `rb_rescue2`,
  `rb_mutex_synchronize`, `rb_thread_call_with_gvl` or
  `rb_thread_call_without_gvl` calls can return any word, such as a count.
  zr took 36 for an exception, and a collection in an ensure function
  crashed on a word that was a multiple of 8.
- An exception that C raises itself, out of an ffi or Fiddle call or out
  of a function of an `st_table`'s type, was lost.
- With zr's port of ffi: an exception in a callback reaches the thread
  whose C call ran it, also when other threads call C meanwhile; the last
  callback of a C call decides whether the call raises; `long_double` has
  the host's own format on Linux; `attach_variable`'s writer works;
  `FFI::Platform::GNU_LIBC` and `RTLD_DEEPBIND` are glibc's; and
  the collector frees the closure of a `FFI::Function` that nothing uses.
- A static musl binary, which has no dynamic loader to open libffi with,
  raises LoadError at its first ffi function. It crashed.
- A static musl binary that `musl-gcc` links with lld or with mold before
  2.40 starts. Those linkers put the dynamic loader that `musl-gcc` names
  into the binary, and the loader crashed. Ubuntu 24.04 and Debian 13 have
  such a mold, which zr uses when it is on the PATH.
- A thread that waits for the GVL after C gets it when another thread
  gives it away with nothing to run.
- `Thread#status` is `"sleep"` and `Thread#stop?` is true while the thread
  runs C without the GVL.
- A String key of a Hash, and a String that `-str` returned, stayed in
  memory until the program ended. The collector now frees each one that
  nothing uses.
- `defined?(x)` returns a US-ASCII String, as in ruby, and `-"text"`
  returns a String of the literal's own encoding when another String with
  the same bytes came first.
- A program could crash in the collector some time after a call of
  `instance_exec`, `instance_eval` or `class_eval` whose block ran for
  more than two collections.
- A program could crash in the collector some time after the first call of
  a method that `define_method` made under `module_function`, or of a copy
  of any `define_method` method: one in a `Method`, or one in a subclass
  that changes its visibility.
- A warning about a redefined method could crash when a collection ran
  while zr made its text. So could the warnings of `alias`, of an unused
  block and of a deprecated constant, and `Complex.polar` with Floats.
- `GC::Profiler.raw_data` could give wrong rows, or crash, when a
  collection ran while it made them.
- `"#{a}#{b}"` turns `a` to text before it runs `b`, as ruby does, and a
  caller's line in `to_s` is the line of the `#{`. zr ran all parts first.
- `to_sym` makes a Symbol of broken US-ASCII, UTF-16 and UTF-32 text, as
  ruby does, and its error for other broken text has the encoding's name.
- `Integer#upto` and `Integer#downto` go on past the last 62-bit number,
  and their enumerators have ruby's sizes, also for a Float stop.
- An interpolated String, the name of a Symbol, a String after `<<`, and
  one that `String.new` makes with an encoding know as much of their bytes
  as in ruby, so `ObjectSpace.dump` shows the same `coderange`. A byte
  above ASCII that `<<` adds to a broken US-ASCII String leaves it
  US-ASCII.
- `0.0 / 0.0` is a NaN with a clear sign bit on x86-64 too, as in ruby, so
  `[0.0 / 0.0].pack("G")` gives the same bytes on each processor.
- Under wasm, a search for a byte in a String with a character past 0x7f
  could give a wrong result.
- A program can remove, undefine or replace a method of the core, such as
  `Array#each`, or a constant of it, such as `ArgumentError`. The core
  library and eval go on with their own, as ruby's C does. Such a program
  crashed, or stopped in the middle of an error message. A `Module#===`
  that the program wrote decides its `rescue` clauses, as in ruby.
- A core method that asks for the code that called it can be all that a
  thread, a fiber or an `at_exit` runs: `Thread.new("1", &method(:eval))`
  crashed. `binding`, `local_variables`, `autoload`, `Module.nesting`,
  `block_given?` and their like now give ruby's answer or error there.
- `f(k: 1, &object)` passes the keywords to `f` when the block comes from
  `object.to_proc`. They went to `to_proc`, or the call crashed.
- The keywords of a call that a Ractor cannot make (the method is another
  Ractor's block) no longer go to a later call, which could crash. An
  `initialize` of an exception that raises each time ends in a
  SystemStackError in a Ractor too.
- The report of a RuntimeError whose `detailed_message` gives no String says
  `unhandled exception`, as ruby's does.
- A program's own `Warning.warn` can raise, and it can change the class or
  the constant that the warning is about. zr dropped the exception, and
  wrote into memory that it had freed.
- `private`, `module_function` and their like take an Array only as their
  one argument, make the copies that ruby's make, and give their warnings
  in the order of ruby 4.1, as `def`, `alias` and `remove_method` do.
- A child process no longer waits forever in a collection when the parent
  forked while another of its threads waited or ended.
- zr builds `send("\xFF")`, a `redo` in an argument, and a superclass or a
  receiver that is an expression with a block. It stopped with an internal
  error, or the program crashed.
- A `return` in an eval, in a class body or in a block of either ends what
  it ends in ruby: the method, the lambda or the file around it, or, in a
  thread or a fiber of its own, nothing (LocalJumpError).
- A bare `super` in an eval passes the parameters of the method also from
  inside a block or another eval.
- `Thread.new`, `Thread.start`, `Fiber#transfer`, `Enumerable#entries`,
  `to_a` and `reverse_each` pass keywords on.
- An error in the conversion of a `*value`, a `**value` or a `&value` has
  the line that ruby gives. The parser's warnings for the string of an eval
  go to the program's `Warning.warn`.
- `each_slice`, `each_cons`, `each_with_index`, `each_with_object` and
  `to_h` give the `each` of a program's class the value that ruby gives.
- `pack` keeps what it wrote to `buffer:` before an error, and `unpack`
  with a block gives it the values before one. `unpack1` goes on to the
  next directive when the text has no number for the first one, an `@` at
  the end of a template moves nothing, and `pack("f")` rounds a NaN and the
  largest numbers as C does. A count that no memory can hold raises
  NoMemoryError.
- `format("%s", x)` writes `#<X>` with its address for an object whose
  `to_s` gives no String, and `%d` does not use an `Integer#to_s` of the
  program.
- `define_method` and `attr_accessor` in a method make public methods,
  whatever the class body around the method set. `Module.nesting` in the
  string of an eval starts at the scope of the eval. `Hash.new` refuses a
  lambda that does not take two arguments. `Method#parameters` lists the
  required keywords first. `Thread#inspect` names the line of the block.
- Eval on wasm32-wasi (and with `ZR_EVAL=walk`), which walks the tree of the
  string: `Ractor.shareable_proc` of a block in the string crashed. An eval,
  a `binding` or a block in the string has the locals of the string, not
  copies. A `break`, `next`, `redo`, `retry` or `return` ends the scope that
  it ends in ruby, and no `rescue` sees it. Backtraces, `caller`, `super`,
  `block_given?`, `$~`, `parameters`, `arity` and `source_location` are
  those of the string's code.
- A program's class can have a method with the name of a core one, such as
  a subclass of Array with a `size` or an object with its own `is_a?`. The
  core library calls its own methods, as ruby's C does, and calls the
  program's only where C sends the name: `to_s`, `==`, `<=>`, an
  Enumerable's `each` and their like. Such a class changed the result of
  other core methods, or crashed them.
- A program no longer meets the helper methods of zr's core library:
  `respond_to?`, `methods`, `method` and `send` find none of them, and
  `method_missing` gets the call.
- These gave a crash, and now give what ruby gives: `Array#[]=` with a
  `to_ary` that returns no Array, a negative or a Float level for the
  `backtrace` of a fiber or a thread, `Module#autoload?` with no argument,
  `Etc.getpwnam` and `Etc.getgrnam` with a `to_str` that returns no String,
  `write_nonblock` with a `to_s` that returns none, `YAML.unsafe_load` of
  an exception whose class is not one, `Marshal.load` of a record that
  does not fit its class, and `inspect` of an exception whose `to_s` gives
  an object that has no String for itself either.
  `OpenSSL::Cipher#ccm_data_len=` raises for a cipher that is not CCM,
  where ruby crashes.
- A garbage collection after `find` could crash. The `find` of a Hash, a
  Range or any other Enumerable but Array left an old object that points at
  a stack frame which has ended.
- `Array#pop(n)`, `Array#shift(n)` and `Hash#rehash` no longer read freed
  memory when the conversion of `n`, or a key's own `hash` or `eql?`, changes
  the Array or the Hash.
- With a key that changed after it was stored, `Hash#transform_values!`
  could run forever, `Hash#shift` gave the same pair again each time, and
  `delete_if`, `select!`, `reject!`, `compact!` and those of a Set kept the
  pair. They change the pair in its place now, as ruby does. `Hash#shift`,
  and `first` or `each` after deletes, no longer go over the deleted pairs:
  50,000 shifts took 0.8 s, and take 3 ms.
- A finalizer never runs inside another one, as in ruby. Finalizers that
  make objects with finalizers ran inside each other without a limit, and
  such a program could run for minutes. What `Thread#kill`, `Thread#raise`
  or `Timeout` sends to a thread while a collection runs finalizers there
  arrives after them. It got lost.
- A `Timeout`, `Thread#raise` or signal that ended a `map` or `select` of
  an Array left two frames of it on the stack. When the program then ran
  the same line again, the next garbage collection or backtrace could run
  forever.
- A signal that comes just as the program starts to wait (`sleep`, `gets`,
  `IO.select`, `accept`, `Queue#pop`) runs its trap at once, or ends the
  program. zr noticed it only when the wait ended, so now and then a
  server ignored a SIGTERM until its next client came.
- Ctrl-C and other signals work while a program runs C without the GVL (an
  ffi function with `blocking: true`, `rb_thread_call_without_gvl`). zr
  noticed them only when the C returned. A signal stops the C of the main
  thread, as in ruby, and `Thread#raise` no longer misses C that is only on
  the way to its system call.
- On macOS, a signal that comes just as one thread takes over from another
  reaches the program within 100 ms. It waited until the main thread ran,
  so a program whose main thread waits for the others could miss a Ctrl-C.
- `rb_nogvl` follows its flags `RB_NOGVL_INTR_FAIL` and
  `RB_NOGVL_PENDING_INTR_FAIL`, and `rb_thread_call_without_gvl2` does not
  run its function while an interrupt waits.
- In the child of a `fork` inside a fiber, the other fibers of the thread
  can go on, and a thread can run C without the GVL. These raised "fiber
  called across threads" and a NoMethodError.
- A program whose main thread sleeps while its other threads wait for work
  runs on until a signal ends the `sleep`, as in ruby. zr ended it with
  "No live threads left. Deadlock?". A deadlock is now only what ruby calls
  one: each thread waits for another thread.
- A thread that sleeps in its `ensure` clause no longer keeps the program
  from its end. `Thread.handle_interrupt` with Object or Integer holds a kill
  back too, and a `sleep` under a mask goes on to its end.
- A recursion out of a `rescue` that never ends raises SystemStackError
  after a fraction of a second. Each of its errors kept a backtrace of the
  whole stack, so the program took more than 12 GB and ended. An error now
  shares the backtrace of the calls that go on since the last one. So a
  `raise` deep in nested calls takes as long as one at the top.
- An endless recursion whose calls keep more and more memory (arguments
  that grow, a longer and longer String) raises SystemStackError too. With
  more than 1 GB in use, a stack ends at the depth that ruby's has room for.
- `$DEBUG` with a `$stderr` whose `write` raises ends in a SystemStackError,
  as in ruby, and the report of a `raise` reads `$!` as ruby's does.
- A Proc from a fiber or a thread that ended raises LocalJumpError at its
  `return` or `break`. When another fiber had taken over the stack, it could
  leave a method there.
- A message that names a class or a module whose `inspect` raises, is
  undefined, or sends the missing method again has ruby's plain name for it,
  such as `#<Class:0x...>`. It called `inspect` until the stack was full, or
  the program stopped with a bug report. So did the `inspect` of a refinement
  of a class whose `to_s` gives no String.
- `KeyError.new("x", key: 1)`, `NoMethodError.new`, `Interrupt.new` and
  `Module#dup` work while a TracePoint for C calls is on. They crashed.
- `alias $stdout $log` gives the name to the program's variable for the
  program's code alone, and so for the other variables of ruby. The core
  library read the program's variable too, and `puts` never returned.
- `inspect`, `==`, `hash` and `Marshal.dump` of data that is nested very
  deep end soon: with 20,000 levels in 0.1 s, where the time grew with the
  square of the depth.
- `eval` of code that is nested too deep raises its SyntaxError soon. The
  error for 12,000 open brackets took 10 s, and takes 0.3 s.
- `$~` and `$_` belong to one call of a method. In a method that calls
  itself, a match in a block of the outer call set the `$~` of the inner
  one. A Binding shows the `$~` of its own call too, also after that
  returned, and so do the blocks that a string of code makes. A `gsub` or a
  `scan` deep in nested calls no longer searches the whole stack.
- `CGI.unescapeHTML` leaves the program's `$~` as it was.
- A continuation (`callcc`) that goes back into a core method that ended,
  such as `inspect`, `join`, `==`, `hash` or `catch`, or into the arguments
  of a call, finds what the method had then. The program crashed or never
  ended. A method's locals keep their newest values in every method, also
  in one without a block. `Enumerable#sort_by`, `min(2)`, `Marshal.dump`,
  `Marshal.load` and the methods that walk a Hash raise ruby's error for
  such a call, for example "sort_by reentered".
- The `inspect` and the `==` of a Hash are iterations of it, so a member's
  own `inspect` or `==` cannot add a pair: ruby's RuntimeError. A Hash whose
  members made it longer grew until the memory was full.
- A copy of a Set (`dup`, `|`, `-`, `replace`) and `Hash#except` do not ask
  the members for their `hash` again, and `Hash#delete` asks its key once.
- A program's own object as `$stdin`, `$stdout` or `$stderr` gets the calls
  that ruby makes of it. So ARGF sends such a `$stdin` the method that the
  program called, for example `readline`, `tell` or `binmode`.
- `methods`, `instance_methods`, `constants`, `class_variables` and their
  like take one argument at most. `Dir#seek`, `Random#marshal_load`,
  `IO#initialize_copy`, `IO#close_read` of a file that is open for both, and
  `initialize` of a frozen Struct or Data make ruby's checks.
- A Hash finds a key by the key's own `eql?` also when its class is a
  subclass of String, Array or Regexp, and hashes the last two by their own
  `hash`. An object whose own `respond_to?` denies `to_str`, `to_ary` or
  another conversion is not converted.
- C API: `rb_num_coerce_relop` and `rb_num_coerce_cmp` crashed when `coerce`
  returned no pair, and so did a call of `Array#[]` with no argument.
  `rb_respond_to`, `rb_eql`, `rb_cmpint`, `NUM2DBL`, `rb_enc_get_index` and
  `rb_io_descriptor` send an object what ruby's send it. `rb_struct_new`
  runs `initialize`, and not a `new` that the class defines.
- A core method that calls itself until the stack is full raises its
  SystemStackError in 0.1 s. An exception whose message is itself took 35 s.
- A method that needs more memory than there is raises NoMemoryError, which
  the program can rescue: `[1] * n`, `fill`, `first(n)`, `+`, `map`, `sort`,
  `join`, `pack`, `unpack`, `format`, `gsub`, `inspect`, `Random.bytes`,
  arithmetic on large Integers, StringIO, zlib, and the C API's
  `rb_ary_new_capa`, `ruby_xmalloc` and `rb_str_new`. zr ended the program
  for most of them. When many small objects fill the memory, the program
  gets the error too, where ruby ends with "[FATAL] failed to allocate
  memory".

## [0.1.0] - 2026-10-20

The first public release.

### Added

- `gem install zr` installs the `zr` command on ruby 4.0 or later: `run`,
  `build`, `gems`, `inspect`, `diff`, `doctor`, `cache`, `version` and
  `help`. CI runs zr on ruby 4.0 and 4.1; on another series, zr gives a
  warning. Whatever ruby runs zr, a program gives the output of the
  pinned ruby, 4.1.0-preview1. The gem has no dependencies: it carries the pinned ruby's
  standard library (`vendor/ruby`), so the install downloads only zr, and
  compiles nothing.
- On arm64 macOS and on x86_64 and aarch64 Linux (glibc and musl),
  `gem install zr` selects a platform gem that carries the runtime for
  that host, so the first build builds no runtime and takes seconds.
  `gem install zr --platform ruby` installs the gem with no runtime.
- Each commit on `main` that CI passes has a snapshot: a GitHub
  prerelease with the gem, of version `X.Y.Z.g<sha>` (the first 7
  characters of the commit's SHA), and its attestation.
- `zr cache fetch` downloads the runtime that the release built for a
  target, so the first build takes seconds, not minutes. `zr cache
  export` and `zr cache import` move a built runtime between machines.
  A runtime names zr's files below `/zr`, not below the install's path,
  so one runtime serves every install of a version.
- `Zr.build` (`require "zr"`) builds a program from Ruby, as `zr build`
  does, and returns a `Zr::Result`. An error that the caller can fix
  includes `Zr::Error`. This, `Zr::Result` and the error classes are the
  public API; every other constant under `Zr::` is internal.
- A compiled program gives the pinned ruby's output byte for byte, or zr
  refuses it at build time with exit status 3. A refusal gives the
  file, the line and the column, the form, the source line with a
  caret, and a link to `docs/reference/support.md`, which lists what
  zr refuses.
- Targets: `aarch64-apple-darwin` binaries and `wasm32-wasi` modules on
  any host, static `aarch64-linux-musl` binaries with a musl toolchain,
  and object files. zr links a macOS binary itself, so it needs no C
  compiler and no linker.
- Experimental Linux targets (CI runs a slice of the program tests on
  them): static `x86_64-linux-musl`, and dynamic
  `x86_64-linux-gnu` and `aarch64-linux-gnu`, which load on glibc 2.35
  and later (Ubuntu 22.04, Debian 12). An x86-64 backend emits
  x86-64-v2 code. A glibc binary links through the host's `cc`,
  exports the C API to the C extensions that it loads, and sorts as
  glibc's `qsort_r` does, so equal elements keep ruby's order there.
  `RUBY_PLATFORM` is `x86_64-linux` or `aarch64-linux`, as ruby gives
  it. `zr inspect` prints the glibc that a binary needs.
- zr's own code has no C. prism 1.9.0 parses through a Ruby port of its C; zlib is
  a port of zlib 1.3.1; `Regexp` is a port of Onigmo, CRuby's
  engine; json, psych (with libyaml), openssl, socket, digest, date,
  stringio, strscan, bigdecimal, nkf, ffi, rbs and others have Ruby ports
  of their C halves, so rdoc, typeprof and repl_type_completor run too. `require "openssl"` in a macOS binary opens the
  host's OpenSSL 3 when it runs.
- A program can require all of ruby's library, and a pure-Ruby
  gem through a literal `$LOAD_PATH`. A program that evals, or requires
  a computed name, carries the compiler (native targets) or a
  tree-walking interpreter (wasm32-wasi).
- zr runs on the host's ruby. A build keeps the runtime, the prelinked
  image and each file's machine code in one content store (`<cache>/store/`), which `zr cache` shows and
  cleans. Each build names in a root what the next build needs, so a
  clean keeps it, and an installed zr evicts the entries used longest
  ago to stay under `ZR_CACHE_MAX_GB`.
- `zr run` and `zr build` find gems as ruby does, from the
  environment. With `BUNDLE_GEMFILE` (which `bundle exec` sets), they
  read every gem of that Gemfile's lock before zr's standard library.
  Without it, they read the newest version of each gem that rubygems
  has installed on its path (`GEM_PATH`, `GEM_HOME`), after zr's
  standard library. An installed gem newer than zr's copy comes first,
  and so does the version that a literal `gem "name", "requirement"`
  line in the main file asks for, and so does a gem whose own C the
  build links (`--native-ext`). The build cache key includes the gem
  path variables and the time of each gem directory's `specifications`,
  so a `gem install` or `gem uninstall` makes the next build find the
  gems again. zr reads the lock with its own copy of bundler and needs
  no `bundle exec`. A gem with a C extension that zr does not port, or
  a port's gem outside the versions whose C zr implements, stops the
  build at its `require`.
- `zr gems` lists the gems that a build reads and where each comes
  from (`stdlib`, `port`, `Gemfile.lock` or `installed`). Each binary
  carries a manifest of its gems, which `zr inspect` and
  `zr build --print-gems` print. `zr diff` runs a
  program under ruby and as a zr binary, and names and shows the
  difference. ruby runs with the same environment, as `bundle exec
  ruby` when `BUNDLE_GEMFILE` is set.
- A literal `require` in the program's own files that zr cannot find
  stops the build with the fix, unless `rescue LoadError` guards it
  or the build has `--allow-runtime-require`.
- `zr doctor` checks the ruby, the host, each target, wasmtime, OpenSSL,
  the standard library and the cache, and says
  what to do for each problem. [How to install zr](https://github.com/ryanseys/zr/blob/v0.1.0/docs/how-to/install.md)
  shows how to get ruby, and lists each problem and its fix.
- An error prints one line and no backtrace (`ZR_DEBUG=1` shows it).
  A bad `ZR_*` value exits with status 2 and names a value that works.
  Ctrl-C exits with status 130. Every command takes `--help`, and a
  mistyped command gets a suggestion.
- The first build says that it builds the runtime, which takes some
  minutes one time. Two builds at once build the runtime one time.
- A binary loads on macOS 14 or later, and its `RUBY_PLATFORM` is
  `arm64-darwin23`, the platform of macOS 14. A glibc aarch64 Linux
  runs the static `aarch64-linux-musl` binary, and links it with
  `musl-gcc` or `$CC`. On a host that runs no native target, `zr run`
  says to use `--emit wasm`.
- MIT License. `THIRD_PARTY_NOTICES.md` names every part from other
  work, and `licenses/` holds the license texts that have no other copy
  in the gem.
- Documentation in `docs/`: tutorials, how-to guides, reference and
  explanation, with a performance page and a support page that
  `zr-dev gen` writes from the benchmark reports and from the compiler.
- A program can run a gem's real C extension (`--native-ext NAME`, or
  `ZR_NATIVE_EXT`) through zr's own copy of ruby's C API, on
  macOS and in a static aarch64-linux-musl binary. `--ext` chooses
  whether the binary links the extension's objects (the default),
  embeds its bundle, or loads the bundle when it runs. When the gem's
  install kept no compiled code, zr runs its `extconf.rb` and builds
  it. `zr doctor` counts the installed gems whose extension is ready.
- `zr` is also a ruby: when its first word names no command, it takes
  ruby's command line (`zr app.rb`, `zr -e CODE`, `zr -lane ...`), and
  builds and runs the program as `zr run` does.
- A `case` whose `when` values are all symbol literals compares the
  subject with each symbol, with no send of `===`, while no program
  redefines or prepends `Symbol#===`.
- `zr -h` prints a short usage that fits a terminal of 80 by 25.
  `zr --help`, `zr help` and `--dump=help` print the full usage, in lines
  of at most 80 columns.
- A fatal signal, a runtime bug and `rb_bug` write ruby's bug report
  (`[BUG]`) to the file or command that `RUBY_CRASH_REPORT` or
  `--crash-report` names, and end the program by the signal.
- zr gives the behavior of ruby 4.1, the pinned ruby: a `Regexp` and the
  result of `Symbol#to_s` are frozen; `&nil` block parameters and nested
  `for` targets compile; `Ruby::SourceRange`, `#source_range`,
  `#syntax_tree`, `Ruby::Prism` and `Proc#refined` are there; so are
  `Integer#bit_count`, the bit methods of `String`, `Module#descendants`,
  `Range#clamp`, `MatchData#integer_at`, `ENV.fetch_values`, `Dir.scan`,
  `autoload_relative`, and pack's `R`, `r`, `x!`, `@!` and `^`. Ractors
  follow 4.1's rules for class ownership, ports, `value` and `monitor`.
  `GC.stat` takes `scope:`, and `IO::Buffer` is split into `Storage` and
  `Slice`. The messages that 4.1 changed are 4.1's.
- The ports follow the C of the gems that ruby 4.1 ships (openssl, date,
  digest, psych, stringio, io-console, bigdecimal and prism). The C API
  follows 4.1's layouts and functions, also for a bundle that links
  ruby's shared library.
- `SCRIPT_LINES__` keeps the lines of each file that a `load` or a
  `require` runs, in the encoding of the file's magic comment.
- TracePoint and Coverage give ruby's events and counts:
  - `:c_call` fires for the methods that ruby's C calls by name, such as
    a Symbol block's send and an `Enumerator#each`;
  - `TracePoint#enable(target_line:)` refuses a line that the target
    never fires;
  - `Coverage.start(branches: true)` counts every branch, also in eval
    code and in files required at run time, and in walked eval code;
  - `oneshot_lines` lists each line in the order of its first run;
  - a `-r` library that starts Coverage measures the main script.
- `RubyVM::InstructionSequence` gives debugger-grade ISeqs without
  instructions: `of` a method, block, class body or backtrace location,
  `each_child`, `trace_points`, `node_id`, `script_lines`, `to_a`'s
  header and `RubyVM::INSTRUCTION_NAMES`. The debug gem's line
  breakpoints resolve when their file loads.
- `IO#close` interrupts each fiber that waits on the IO through its
  scheduler's `fiber_interrupt`, as ruby does.
- `Integer::GMP_VERSION`, `Time::tm`, and a `RubyVM` without `YJIT` and
  `ZJIT`, as on a ruby built without JIT support; `--jit`, `--yjit` and
  `--zjit` warn as such a ruby does.
- `zr` run under the name `ruby` answers `--version` with ruby's
  description, and names itself in its errors.
- A program with eval support keeps the machine code of each file and
  eval string that it compiles as it runs, and its next run maps that
  code with no compile (`<cache>/store/loaded/`; `ZR_CODE_CACHE=0`
  turns it off). `zr run` also keeps the binary of such a program when
  a require stays for the run time.
- A default or bundled gem is active from the first `require` of one of
  its files, as in ruby, and `Gem::Specification` lists every default
  and bundled gem of ruby's install, also in a binary that runs where
  no zr is installed. An installed gem is active from the first
  `require` of one of its files, as in rubygems. Only the gems of the
  build's Gemfile.lock are active from the start, as under bundler's
  setup.
- A program's own `Kernel#require` (bootsnap's, zeitwerk's, a test's
  stand-in through `define_method`) hears each literal `require`, also
  of a file that the build compiled in.
- A binary reads RUBYOPT as it starts: `-d`, `-w`, `-W`, `-v`, `-E`, `-U`
  and `--backtrace-limit`, before the switches of its build.
- A build for this host links json's own C extension, as the pinned ruby
  installed it, in place of zr's port (`ZR_NATIVE_EXT=-json` keeps the
  port). A json outside the versions that the port implements builds
  without its C part, or with its own C under `--native-ext`, where it
  used to stop the build.
- stringio, strscan, date, digest, etc, fcntl, bigdecimal, nkf, syslog,
  rbs, racc, ffi, prism and zlib link their own C extensions too, the default gems' from the pinned ruby's arch directory:
  stringio passes more of its own tests than its port did. The C
  API gains the transcoder (`rb_econv_*`), `rb_check_funcall`,
  `rb_check_id`, `rb_ext_resolve_symbol` and the other functions that
  their C calls.
- Core methods take an argument that only converts, as CRuby's C takes
  it, also a BasicObject that undefines every method: an object with
  `begin`, `end` and `exclude_end?` as a Range, an object whose `to_io`
  gives an IO for File's times and FileTest's checks, and `to_str`,
  `to_int`, `to_f` or `to_path` where the C converts with them. The
  core's comparisons by identity and its truth tests send nothing to
  the argument.
- Calls make no more Arrays or Hashes than ruby's VM, in each of CRuby's
  allocation checks of method calls and Proc#call: a splat's arguments
  go on a reused per-task stack, a lone `**h` is lent to the callee and
  copied only where the callee keeps it, a kwrest keeps the Hash that
  the call built, and a def whose `...` only forwards passes its
  arguments on in place. A yield passes keywords as a call does.
- A program reads the `RUBY_GC_*` variables as it starts, as ruby does,
  and under `-w` reports each value it reads or ignores in ruby's words.
  `RUBY_GC_HEAP_OLDOBJECT_LIMIT_FACTOR` sets when a major collection runs.
- An object becomes old after it lives through three collections, as in
  ruby, so a short-lived object does not wait in the old generation for a
  major collection. `ObjectSpace.dump` gives its age and generational
  flags as ruby does.
- The heap gives memory back: a full collection returns each free page,
  also in a part of the heap that still holds live objects, and a heap
  keeps free room for its live set as a whole, not for each cell size.
  An eval loop, and classes or refinements made in a loop, keep the
  process's memory flat. `Process.warmup` makes each object it keeps old.
- A String keeps its coderange as ruby does, and `ObjectSpace.dump` writes
  it, `"unknown"` until a scan. `Process.warmup` scans each String and
  gives back every empty page of the heap.
- Unicode case mapping, case folding and `String#inspect` run about eight
  times faster, and long Integers' bitwise operators, shifts, squares,
  divisions and `Integer.sqrt` faster too (`Integer.sqrt` of a 90,000-bit
  square took a minute).
- Each thread runs on an OS thread of its own under a GVL, on macOS and
  Linux, as in ruby: C without the GVL (`rb_thread_call_without_gvl`, an
  FFI function with `blocking: true`, Fiddle) runs on its thread while
  the others run, `Thread#native_thread_id` is the OS thread's id, traps
  run on the main thread, and a fork keeps only the thread that forked.
  `ZR_THREADS=green` puts every thread on one OS thread, as on wasm.
- `Ruby::Box` (`RUBY_BOX=1`, as in ruby: no other value enables it) prints
  ruby's experimental notice after the program's switches, so
  `-W:no-experimental` silences it.
- A `Ruby::Box` starts with a copy of the load path as the program started
  with it, and its `require` of a Ruby library on that path runs a copy of
  the library for the box, nested requires included.
- A binary runs its compiled-in libraries where they are not on disk. The
  install prefix (`ZR_PREFIX`) defaults to the directory that the build
  compiled ruby's library from, not `~/.zr`, so `$LOAD_PATH` names the
  compiled files. `File.exist?`, `File.file?` and `File.readable?` find
  such a file, and the files that a library reads as data by a path from
  its own directory (`File.read(File.join(__dir__, ...))`, as rubygems
  does) are carried in the binary. A library that searches the load path
  for files to `Kernel.load` (irb's locale messages) finds them too.

[Unreleased]: https://github.com/ryanseys/zr/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/ryanseys/zr/releases/tag/v0.1.0
