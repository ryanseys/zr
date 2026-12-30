# Questions and answers

## Why one ruby version?

zr targets the latest Ruby 4 release, and promises the output that the
ruby in `.ruby-version` gives. Each test compares zr's output with an
expected output from that one ruby, and zr compiles that ruby's own
library, which zr carries, into each program. The host ruby only runs
the compiler, so zr runs on any ruby 4.0 or later. On a ruby of another
series than the pinned one, zr gives a warning: the programs that it
builds still give the pinned ruby's answers. A ruby older than 4.0 is
refused. See
[The pinned ruby is part of the toolchain](the-contract.md#the-pinned-ruby-is-part-of-the-toolchain).

## What happens when my program uses something zr does not support?

`zr build` stops with exit status 3, before it writes a file. The
message gives the file, the line and the column, the form, and the
source line with a caret under the form. zr does not build a binary
that can give an answer different from ruby's.
[What zr supports](../reference/support.md) lists the refused forms and
libraries.

## Can I use gems?

You can use every library that ruby ships, and a pure-Ruby gem
that you add to `$LOAD_PATH` with a literal path. You cannot use a gem
that needs a C extension, unless zr has ported it (zr has ports of the
C of json, psych, zlib, digest, openssl, socket, stringio, strscan,
date, bigdecimal, nkf, ffi and others). See
[How to use a library or a gem](../how-to/use-a-library-or-gem.md).

## How large is a binary?

A binary contains the whole runtime and core library, so even "hello
world" is tens of megabytes, and a WASI module is larger. A program
that calls `eval` also contains the compiler, which makes it some
times larger. [Performance](performance.md) gives the size of the
binary of an empty program in the newest measurement.

## How fast is it?

Over the benchmark programs that run long enough to measure, a binary
takes less time than ruby and than ruby with YJIT (the geometric mean),
and an empty program starts faster than ruby. Some programs are slower
than ruby, for example those that spend their time in a Regexp.
[Performance](performance.md) has the numbers for each program; a
tool writes that page from the last benchmark run.

## How long does a build take?

The first build on a machine builds the runtime and caches it: some
minutes on a Mac. After that, a small program builds in about half a
second, and a large one (all of bundler) in about six seconds.
`zr cache clean` frees the cache of older versions.

## Which machines can build, and which can run the output?

Any host with ruby 4.0 or later can build a macOS arm64 binary, a WASI module
and an object file. Only an Apple Silicon Mac runs the macOS binary.
A Linux binary (aarch64 or x86_64, static with musl or dynamic with
glibc) needs a Linux host of that machine with `cc`, or a cross
toolchain. The x86_64 and glibc targets are experimental: CI runs only
a slice of the program tests on them. zr builds no binary for an Intel
Mac or for Windows, and does not run on Windows; use WSL 2 there.
`zr doctor` shows what this host can build. See
[Targets](../reference/targets.md).

## Does a binary need anything to run?

A macOS or Linux binary needs nothing: no ruby and no gems. A gem's C
extension (`--native-ext`) is linked into the binary. A macOS program
that requires `openssl` needs OpenSSL 3 on the machine that runs it. A
Linux binary is static and cannot open OpenSSL, so its
`require "openssl"` raises `LoadError`.
A WASI module needs an engine such as [wasmtime](https://wasmtime.dev).

## Why do some paths in a backtrace start with /zr?

A binary names the files of ruby's library and of zr's runtime below
`/zr` (for example `/zr/vendor/ruby/lib/ruby/4.1.0/set.rb`), not
below the directory where you installed zr. Then the runtime that one
install builds is the same for every install, and `zr cache fetch` can
download it. `/zr` is no real directory. A program finds those files
in the binary, and a file that it loads from disk comes from the zr
that built it, or from the zr that runs it (`ZR_HOME`). Your own
program's files keep their real paths.

## Can I distribute the binaries that zr builds?

Yes. zr is MIT-licensed, and a binary contains parts under other
licenses too (Onigmo, MT19937, Ryu, the Unicode data and ruby's own
code). Some of these licenses ask you to give their notices with a
binary copy. See
[What a compiled program contains](../../THIRD_PARTY_NOTICES.md#what-a-compiled-program-contains).

## Why does zr have no C?

So that `gem install zr` compiles nothing, the same source gives the
same bytes on every host, and zr can compile itself. See
[Why zr has no C](why-zr-has-no-c.md).

## My program gives a different answer from ruby. What do I do?

That is a defect in zr: zr must give ruby's answer or refuse. Reduce
the program to a few lines, and open an issue with the program, what
ruby prints, what the binary prints, and the output of `zr doctor`.
[How to debug a wrong answer](../how-to/debug-a-wrong-answer.md) helps
you find the cause.

## How does zr compare with TruffleRuby, mruby, ruby.wasm and others?

See [zr and other Rubies](zr-and-other-rubies.md).
