# Memory and the collector

This page explains how a compiled program allocates objects and frees
them, and why the collector has its design. The layouts that it uses
are in [Runtime layouts](../reference/runtime-layouts.md).

## A precise collector

zr's collector is a mark-sweep collector that does not move objects.
It is *precise*: it knows every place where a live `Value` can be, and
it reads only those places. It never scans the machine stack for words
that look like pointers.

A precise collector needs help from the compiler, and zr is the
compiler, so it can give that help. The alternative, a conservative
scan of the stack, keeps garbage alive when an integer looks like a
pointer, and a missed root then fails rarely and at random. With
precise roots, a missed root fails at once under `ZR_GC_STRESS=1`.

## Frame records: where the roots are

Every compiled Ruby function keeps a *frame record* in its machine
frame. The record contains the function's self, its line, and a slot
for every `Value` that the function keeps: its locals, and the
receiver and arguments of a send while the next argument is evaluated.
Each record links to the record of its caller, and the task keeps the
newest one. The collector walks that chain.

This gives one rule that the whole compiler obeys: **no `Value` is
only in a register across a call that can allocate or raise.** A
function stores the value in its record first.

The lowering writes these stores as if they cost nothing: the full
header at entry, each local, each operand of a call, and an empty word
in each slot that is free again. One IR pass (`IR::Passes::Records`)
then moves each store to the paths that need it. It knows for each call
whether the call can read the record. A function or a path with no such
call writes no record, and does not link it into the chain. Before each
other call, the header says which slots hold a `Value` (its `live`
word). So a free slot needs no store, and what an earlier call left in
it keeps nothing alive. All other passes leave the stores to a record
alone. `ZR_VERIFY=1` checks the result: on each way to such a call, each
word that the collector or a backtrace reads has a value.

The kernel obeys the same rule. A kernel def that can reach the
collector (`collects :name`, followed through the call graph) gets a
root frame, and every `Value` that it keeps is in a slot of that frame.
The same pass places those stores.

## Blocks and captured locals

A block literal does not allocate a Proc when the send that has it
runs. The send writes the block's image into a slot of its own frame
record. The image is marked as a stack object, so the collector does
not trace through it. The frame already roots everything that the
image refers to.

A block becomes a Proc cell only when something keeps it after the
call: a `&block` parameter, `proc` or `lambda`, a Binding, a Fiber, a
`define_method` body. At that time, the runtime copies the image to
the heap. Thus no heap object points into a stack.

A `&block` parameter makes that cell only when the method keeps the
block. The compiler reads every use of the name (`Hir::Escape`). If a
method only calls the block (`block.call(x)`), gives it to another
call (`each(&block)`, `super`) or tests it (`if block`,
`block && ...`), the parameter is the block as it came, still on the
caller's stack. Then `block.call` runs it as `yield` does. Any other use (stored, returned, given as
a plain argument, the receiver of another method) makes the Proc in
the prologue. A block inside such a method can also read the
parameter: when the method's scope escapes to a heap Env, the Env gets
a Proc cell in place of the parameter (`zr_env_escape`).

Locals that a block captures follow the same pattern. They start in the
frame's record, and move to a heap Env the first time the scope
escapes.

## The heap

The heap has cells of four sizes: 32, 64, 128 and 256 bytes. Each size
has its own arenas of 8,192 cells. Each arena is aligned, so the arena
of a cell is its address with the low bits cleared. An allocation uses
the smallest size that contains the object and its contents. Short
Strings, small Arrays and the instance variables of an object fit in
their cell. Larger contents go to a malloc block that the sweep frees.

An object of a program's class has a header of 16 bytes and then one word
for each instance variable. The names are not in the object: the header
has the number of their list, the *shape*
([Runtime layouts](../reference/runtime-layouts.md#instance-variables)).
So an object with two instance variables has a cell of 32 bytes, and one
with six has a cell of 64.

Each arena has eight bitmaps before its cells, one bit for each cell:
the marks, the ages, the remembered set, the allocated cells, three
that count the collections of a cell, and the cells that own memory
outside them. The state of a cell is in the bitmaps, not in the cell.
Thus a new arena costs only its bitmaps, a collection does not write the
pages that a fork shares, and every walk of the heap's objects steps
through the allocated bitmap.

The age is also a bit of the object's header (`FL_OLD`). The collector
writes it one time, when the object becomes old at its third collection.
The write barrier of a compiled store tests this bit, because the store
has just read the header.

Each kernel constructor allocates inline, in about eight instructions.
Each size class has a *run*: a stretch of free cells in one arena, with
the address of its next cell and the address of its end. The constructor
takes the next cell, moves the address on, and writes the header. At the
end of the run, the slow path looks for the next one: in the rest of the
arena, then in the arenas that the last sweep left with free cells, then
in a reserved arena, and only then it collects. The cells of a run get
their bits in the allocated bitmap together, when the run ends or when
something reads the bitmap. CRuby 4.1 also allocates from such runs.

A run ends at once when each allocation must take the slow path: under
stress, while something traces allocations, and when the malloc contents
are past their limit. So the fast path has only one test. Every
constructor writes every field of its object before anything can collect
or read it, so the heap never spends time to zero cells.

## When the collector runs

The collector runs only inside an allocation:

- when the arenas of a size have no free cell and none is reserved;
- when the malloc contents pass their limit (64 MiB, or two times the
  live contents at the last collection);
- at `GC.start`;
- at every allocation, under `ZR_GC_STRESS=1`.

A collection is minor or major. A **major** collection marks from the
roots: the frame chain of every task, the kernel's root frames, the
globals, the constant and symbol tables, and the finalizer queue. A
**minor** collection starts its marks from the ages (the cells that
lived through three collections), so the trace stops at every old object
and reaches only what the program allocated since then. It reads again
the arenas that the write barrier marked, for an old object that now
refers to a young one. A minor collection keeps some garbage and frees
no old dead objects. Both wait for the next major collection. This is
the usual generational trade.

A major collection runs:

- when the old generation has doubled;
- after 128 minor collections;
- after sixteen minor collections, while the last major collection freed
  at least a sixteenth of what stayed live;
- after four, if the cells have also reached their share of the machine's
  memory.

A major collection that freed less than a sixteenth shows that the old
objects are the program's lasting data, such as its classes. A trace of
them all is then a waste of time, so the next one waits.

If a minor collection leaves the size class that ran out still short
of free cells, a major collection follows at once, because the heap
did not fill with young dead objects. The exception: if a major
collection ran in the last three collections, it already showed that
live objects fill the class, so the class grows by its whole step. CRuby
also delays a NOFREE major collection for `RVALUE_OLD_AGE`
collections.

Both kinds sweep every arena one word of bitmaps at a time. The cells
that are allocated and not marked died in this collection. The marks
become the allocated bitmap, and that is all that frees most of them: the
sweep does not read or write a dead cell, unless the cell owns memory. A
bit in a bitmap of its own tells that a cell has a malloc'd buffer, a
Hash's entries or a table of ivars, or is of a type that always owns
something. The kernel sets this bit where a cell gets the memory
(`zr_own`), and the sweep visits such a dead cell to free it.
After the sweep, each size class grows to half free, or to a fifth
free when the heap has reached its share of the machine. Finalizers run
later, at a safe point, never inside the sweep.

## When the memory is full

CRuby raises NoMemoryError when `malloc` has no memory for a buffer. When
it has none for an object, it can only write "[FATAL] failed to allocate
memory" and end the program. zr raises the error for both where it can:

- Code that makes a buffer of 4 MiB or more asks for the memory first
  (`zr_memory_p` in `lib/zr/runtime/kernel/value.rb`). When there is
  none, a major collection runs, the code asks again, and then it raises.
- The kernel cannot unwind from inside any other allocation. So each
  collection keeps 16 MiB back that no code uses (`zr_memory_keep` in
  `lib/zr/runtime/kernel/heap.rb`). An allocation that finds nothing else
  takes it, and the next safe point raises the error if a major
  collection cannot replace it. When nothing is kept back, an allocation
  runs a major collection before it ends the program.

If the program needs more than this before its next safe point, it ends
as with CRuby.

## Making a missed root visible

Under `ZR_GC_STRESS=1`, zr poisons a freed cell, and marking stops the
program if it reaches one: a live object that refers to a freed cell is a
root that the compiler missed. Allocation continues after the last cell
it gave out, so a stale pointer finds the poison and not a new object. A
constructor that does not write a field also reads the poison. Without
stress, the sweep poisons only the cells that it visits.

`ZR_GC_VERIFY=1` checks the write barrier at each minor collection, and
that no dead cell owns memory which the sweep was not told of.

## Read the collector trace

`ZR_GC_TRACE=1` prints one line to stderr for each collection, at its
end:

    zr_gc 61 major every malloc pressed heap 8123 live 7900 -> 6100 malloced 3001 of 3129 MB mark 3870 sweep 210 ms

| Field | Meaning |
|---|---|
| `61` | `GC.count` |
| `major` or `minor` | the kind of collection |
| `old`, `every`, `short`, `asked` | for a major collection, why: the old generation doubled; the count of minor collections before it; the minor collection before it left the size class short; `GC.start` or stress |
| `room` or `malloc` | what started it: a size class with no free cells, or the malloc contents past their limit |
| `pressed` | the cells have reached their share of the machine |
| `heap 8123` | the arenas |
| `live 7900 -> 6100` | the live bytes that the last collection found, and that this one leaves |
| `malloced 3001 of 3129 MB` | the malloc contents, and the limit that the collection set |
| `mark 3870 sweep 210 ms` | the time of the trace and of the sweep |

`GC.stat` contains the same totals (`marking_time`, `sweeping_time`,
`major_gc_count`), and `ZR_TIMING=1` prints them for each phase of a
build.

## What zr does not do

zr has no compaction, no parallel marking, and no nursery. A minor
collection here is the sticky-mark-bit kind: it finds the young
objects from the ages in the bitmaps, not from a space of their own.
Nothing moves, so nothing needs a read barrier. These features are
possible later, because the roots are precise.
