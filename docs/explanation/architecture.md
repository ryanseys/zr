# Architecture

This page follows a program from its source to a binary, and explains
why the compiler has its layers.

```
app.rb ───────────┐
lib/zr/runtime/** ├─ prism ─► HIR ─► IR ─► passes ─┬─► native backends ─► Obj ─┬─► Mach-O executable writer ─► binary
                  │                                │                          ├─► ELF object ─► cc ─► Linux binary
                  │                                │                          └─► JIT loader (eval, in process)
                  │                                ├─► wasm emitter ─► WASI module
                  │                                └─► IR interpreter (a second opinion for the tests)
```

Every box is Ruby. The only tools outside zr are `cc`, to link a Linux
binary, and wasmtime, to run modules.

## Parsing: prism

zr parses with prism, the parser that ruby uses. Only ruby's own parser
accepts exactly the programs that ruby accepts, with the same syntax
errors. zr has a Ruby port of prism's C (`lib/zr/runtime/ext/prism/ruby`), so
the compiler parses with the same code on the host and inside a
compiled program. See [Why zr has no C](why-zr-has-no-c.md).

## The HIR: the language, made plain

`lib/zr/hir/` changes prism's tree into the HIR, a tree with one node
class for each kind of construct. The HIR is desugared, with names
resolved: operator assignment, safe navigation, multiple assignment,
interpolation, `case`/`when` and `case`/`in`, and all the parameter
forms become a small set of nodes. The HIR build also follows
`require`s, so a program and every file that it loads are one program.

The HIR exists because the step from Ruby to machine operations is too
large for one pass. Compilers with more than one target keep a layer
for the language above a layer for the machine: ZJIT has an SSA HIR
over a LIR. zr refuses a form that it does not
support in the HIR, with a message that gives the form and the line.

## The IR: one form for every backend

`Zr::Lower` (`lib/zr/lower/`) lowers the HIR to the IR (`lib/zr/ir/`), a
control-flow graph in SSA form with block parameters. Its opcodes are
the `op` type of `sig/zr/ir/inst.rbs`, and it has four types: `i8`, `i32`, `i64` and `f64`. The kernel's
typed lowering (`lib/zr/machine/`) lowers to the same IR. Thus every backend
reads one form, from a program or from the runtime.

The IR has two fixed limits. A function has at most eight parameters,
and a call has at most eight arguments, so no backend needs to pass
arguments on the stack. No call is variadic.

Before a backend gets a function, `IR::Passes` runs the same passes for
every emitter, in this order:

1. It puts copies of small leaf functions into their callers.
2. It folds constants.
3. It makes values of the words of a method's frame record: its local
   variables and the arguments of its calls. The record stays, because
   the collector reads it.
4. It forwards a stored value to a load of the same place.
5. It gives the fast ways through a Ruby method code of their own
   (`IR::Passes::Versions`). An operator tests its operands (are they
   small Integers, is the operator redefined), and a slow path joins the
   fast one after it. On the fast way, each test that passed stays known,
   so the next operator does not do it again. A loop gets one test before
   it for all that its iterations need.
6. It numbers the values over the dominator tree. A load is a value
   too, and stays valid across code that cannot write its region.
7. It moves code that does not change in a loop to the loop's
   preheader.
8. It splits tests into chains of branches, skips a branch that the way
   to it has already decided, and makes jump tables of long chains.
9. It removes the stores to the frame record that no collection can see,
   and moves others to the slow ways that need them.
10. It merges blocks, and removes dead code.

`IR::Verify` then checks the result.

The kernel's gate word is not loaded from memory. It is in a register
of its own (`x28`; a global on wasm). The `gates` opcode reads it, the
defs that set a gate write it, and code that foreign code enters loads
it from its static.

## The backends

The **aarch64 backend** (`lib/zr/backend/aarch64/`) and the **x86-64
backend** (`lib/zr/backend/x86_64/`) select instructions almost one to
one from the IR, and their own assemblers encode them. They share what
does not depend on the machine (`lib/zr/backend/native/`):

- `Sink` makes a cheap value where it is read, so that it uses no
  register between.
- `Split` divides the life of a value that lives across calls, so that it
  is in a register where it is read often.
- `Regalloc` gives each value a register. Values that a move connects get
  one register together when they can. A value that lives across a call
  needs a register that the callee saves; around a call on a slow path, the
  slow path saves the register.
- `Placement` orders the blocks, so that the common path has few jumps and
  the slow paths come last.

They read an estimate of how often each block runs (`IR::Frequency`),
which comes from the loops and from the marks that the lowering puts on slow
paths. The program tests run what they encode on the host.

The **wasm emitter** (`lib/zr/backend/wasm/`) writes one WASI module.
Control flow is a loop around a `br_table` over the function's blocks,
and stack slots are in a shadow stack in linear memory.

**`IR::Interp`** (`test/support/ir_interp.rb`, test support) runs IR
directly. It is not a way to run programs. It gives a second result, so
a miscompile shows as a difference.

## Objects and linking

The backend writes an `Obj`: functions, data, relocations and symbols,
with no file format. Three writers read it:

- `Obj::MachO::Executable` is zr's macOS linker. It links a program
  beside a prelinked image, and writes a complete, signed executable
  that imports only from libSystem.
- The Mach-O and ELF object writers write object files: the cached
  runtime, `--emit obj`, and the ELF objects that `cc` links for Linux.
- `Obj::JIT` loads code into the running process, for the eval
  compiler.

The runtime is large, so zr compiles it one time for each version of
its sources and keeps the object in the cache (`store/object/`, by its
digest).
The build of a program lowers only the program, and zr's linker links
it beside the cached runtime. A cold build assembles the runtime in
parallel worker processes. The result is the same bytes for any number
of workers.

zr also links the runtime one time. `Obj::MachO::Prelink` reads the
runtime object back (and eval support, for a program that evals), puts
it at fixed addresses, applies its relocations, and keeps the result
in the cache as the prelinked image (`store/image/`). Every
binary has the runtime at those addresses:

- The program's code is in a `__PROGRAM` segment after the runtime's
  `__TEXT`, where a branch can reach it.
- The program's data is in a `__DATA_PROGRAM` segment after the
  runtime's `__DATA`.
- The runtime's `__DATA_CONST` starts at a fixed distance after
  `__TEXT`, so the size of the program changes no runtime address.

A link relocates only the program. It writes the runtime's bytes and
page hashes as the image has them, and writes again only the runtime's
slots for names that the program or libSystem defines. The skeleton
(an `image` entry of the cache's store) contains the bytes that every such binary
starts with, and a link clones it where the file system can.

## The runtime

zr compiles the runtime into every program. It has three layers, all
Ruby: the kernel, the core library and the extensions. See
[The runtime](the-runtime.md).
