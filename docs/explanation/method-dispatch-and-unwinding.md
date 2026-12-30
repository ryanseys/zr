# Method dispatch and unwinding

This page explains how a compiled send finds its method, and how
exceptions, `break`, `return` and `throw` move through compiled code.

## A send, from the site

In CRuby, a method call goes through the interpreter's call cache. zr
has no interpreter, so each send site in compiled code owns its inline
cache, in `.bss`: one `CallCache` entry of 64 bytes.

A cache entry has one key: the receiver's class. The site itself tests
its entry. When the class matches, the site calls the method's code
directly.

Most sites give a fixed number of arguments, four at most. They pass
them in registers, as `(recv, cc, blk, a1, ..., an)`, where `cc` is the
address of the cache entry. The entry has the function that takes them
(`zr_entry_call`), and the kernel chose it when it filled the entry, so
nothing is left to check at the call:

- For a def with four parameters at most, each required or optional, it
  is the def's own body, its *direct entry*. The body reads the method
  entry and the node where the method was found from `cc` at its start.
- When the call leaves out some of the optional ones, it is a function
  that passes `undef` for each of them and goes on to the direct entry,
  which then runs their defaults. There is one such function for each
  pair of counts (`zr_fill0_1` to `zr_fill3_4`).
- For a method of the core, it is `zr_builtin_call0` to
  `zr_builtin_call4`, which make the builtin's frame with the arguments
  in it.
- For any other method, and for a wrong count, it is `zr_method_call0`
  to `zr_method_call4`, which put the arguments in memory and call the
  method's generic function.

A site with a splat, with keywords or with more arguments calls the
generic function itself, with `(recv, argc, argv, entry, blk, found)`,
and that function checks the count.

When the entry misses, the kernel tests up to three more entries of the
site, then a global cache, and then walks the ancestors. It makes those
entries when a second class comes to the site, because most sites only
ever see one. The walk applies
refinements, boxes and visibility, uses `method_missing` if it finds
no method, and fills an entry with the result.

zr fills an entry only when nothing else decides the result: no
refinement in use, and no box that shadows the class. A site under
`using` always calls the kernel.

### When methods change

Every change to a method table or an ancestor chain empties all cache
entries (`zr_methods_changed`). The kernel keeps the filled entries in a
list, and each change takes the list apart. So a site needs no second
test for a change, and an entry is never stale.

To empty only the entries of one class or name would miss less after a
change. But Ruby programs change methods mostly while they start, one
def after the other, and then the list is short. The collector also
empties the entries when it frees a class, because a new class can get
the freed address.

The caches that the kernel tests itself (the global cache, the entry of a
`super` site, the table of a `case`) keep the *method stamp* of their
time instead: a word that each change increments.

## Fast paths without dispatch

Some operations do not send while nobody changed them:

- `+ - * / < <= > >= ==` and the minus sign of Integers and Floats are
  inline at the site, behind a *gate*. The gate word is in a register of
  its own (`x28`), so the test is one bit test. A redefinition of one of
  these methods on a core class sets its gate for the rest of the run.
- `recv[i]`, `recv[i] = v` and `recv << v` test for a core Array, Hash
  or String at the site.
- `!` is inline for nil, true and false.
- `is_a?`, `kind_of?`, `Mod === obj` (a `case` arm) and `nil?` use only
  the classes while no class defines the name (a gate for each). A
  class has a rank table of its ancestors from its creation, and a flag
  (`FL_RANKED`) that tells that it is in Object's family and that no box
  changed it. Then `klass.is_a?(mod)` is two ranks and one load, inline
  at the site. A module, or a class without ranks, does the call.
- A `case` whose `when` values are six or more constant paths (`when
  Hir::Send, Hir::Call`) has a table from the subject's class to the
  arm. The table is valid for one cref, one method stamp and one
  constant stamp. On a hit, a tree of branches on the arm index goes to
  the arm's body, with no `===` send. On a miss, the `when` chain runs as
  before, and the kernel adds a row only if each value that the chain
  tested came from its constant's cache entry and has Module#===. A
  `def Foo.===`, a changed Module#===, a Range constant or a box thus
  keeps the chain. A traced program keeps the chain too, so each `===`
  gives its event.
- A cache entry for an attribute reader or writer, a struct member,
  `nil?`, `frozen?`, `Array#size`, BasicObject's `==`/`!=` or one of the
  type checks has a *form*. The site then does the body in place, with
  the entry's own guards. The compiler knows from the names of the file
  which form a site will most likely find, and tells the kernel. An entry
  with that form keeps the class in place of the form's number, so one
  compare tells the site both that the entry is for the receiver's class
  and that it can do the body in place.
- `Klass.new(...)` with no block has a cache entry for `new` and one for
  `initialize`. While `new` is Class#new, the site makes the object and
  sends `initialize` itself, with no frame between them, as ruby's
  `opt_new` does. When `initialize` is the core's (a class with none of
  its own, a Struct or a Data class), the first entry has the address of
  a *maker*, one kernel function that makes the whole object from the
  arguments (`zr_maker`, `lib/zr/runtime/kernel/cache.rb`). A maker that
  gets anything else than plain arguments leaves the call to `new`.

## Floats without objects

A Float that fits is a *flonum*: the Value itself holds the bits. Each
other Float is an object. To make a Value after each operator and to read
it again in the next one costs more than the arithmetic. So the lowering
(`lib/zr/lower/function/numbers.rb`) keeps a double as a double while
only operators read it: `x * x + y * y > 4.0` makes no Value at all.

The code does not know the classes, but it has a good guess.
`Hir::Kinds` (`lib/zr/hir/kinds.rb`) reads all the code that is compiled
together and says for each operand if it can be an Integer or a Float: a
literal, the result of a Math function, an instance variable or a struct
member that gets such a value, an element of an Array of them. An operator
with a Float among its operands tests for that way first. A wrong guess
costs time only, because each operator still tests what it gets, and all
other operands go to an ordinary send.

A local can be a double too. A local that the program gives the result
of such an operator has a second word in the frame record, for the
double. While the double is the local's value, the local's own slot
contains `undef`. The first read that needs an object makes it and stores
it in the slot, so `x.equal?(x)` is true, as in ruby. Only a local that no
block and no binding can see has a second word. (The locals of a block
that runs in place in its method, as in `n.times { |i| ... }`, count as the
method's own.)

## A small def inlined at its site

zr copies a def into each site that calls it
(`Zr::Lower::Function::Inline`) when the def is in the same file, has
only required positional parameters, and has a body of reads: self's
instance variables, readers and type checks of its arguments, fixnum
arithmetic, branches and a return. The site keeps its cache entry and
its class test. When the direct entry of the hit is the def's own body,
the copy runs with no frame.

Every guard inside the copy jumps to the ordinary call, which runs the
def from its start: an entry that misses, a receiver of another kind,
an operator result that is not a fixnum, a gate that is set. Thus the
copy can contain nothing that leaves a trace: no call, no store, no
allocation. The copy and the def's function share the def's cache
entries, so the call after a miss fills what the copy reads the next
time. A program sees no frame for the def, and thus no
`SystemStackError` from it. Nothing in a copy raises, so no backtrace
is taken inside one.

## An iterator run at its site

`ary.each { |x| ... }`, `n.times { |i| ... }` and
`(a..b).each { |i| ... }` with a block literal run in place
(`Zr::Lower::Function::Iterators`): the loop is at the site, and the
block's body is in the site's own function, where the block's locals
are record slots of the site. The site tests the receiver one time: an
Array, a fixnum, or a Range of fixnums, with the method's gate clear.
Any other receiver does the call with the block descriptor.

A block call costs the descriptor, the builtin's frame, the yield, the
block's prologue and its record. In place, zr pays these one time for
each loop. Two frames, the builtin's and the block's, stay under the
caller's frame while the loop runs, and the body's lines go to the
block's frame, so a backtrace from inside is the same as without this.
A pending unwind from the body goes to a region of the site, which puts
the caller's frame back on top before it continues. Only a block with
at most one parameter, no block of its own inside, no binding, no
`super` and no `def` runs this way (`Lower::Scope#iterator_template?`).

## Constants and instance variables

These have cache entries too. The entry of a constant has two keys: the
scope, and a constant stamp.

A function has one entry for all the instance variables of its self. Its
key is the *shape* of the last self: the list of the names that the
object has, in the order in which it got them. The number of the shape is
in the object's header
([Runtime layouts](../reference/runtime-layouts.md#instance-variables)).
So the function compares one word of self with one word of the entry, and
then each `@name` in it is one load of the place and one load of the
value. A shape never changes, so the entry is never stale. When self has
another shape, the kernel does the read or the write and gives the entry
the new shape.

Each write in an `initialize` gives a new object one more name, so the
shape changes at each. zr puts writes that follow each other into one
run (`Zr::Lower::Function::Ivars`): one comparison of the whole header
proves that the object is new, that it is not frozen, and that its cell
has room, and then the run stores the values and the new header. An old
object never passes the comparison, so the run needs no write barrier.

A class and a module have no shape. There the entry contains a guess:
the index where the name was last time. Every use checks the guess, so
the guess can be wrong, but never stale.

## Testing the caches

A wrong cache entry gives a wrong result without an error, so both
values of `ZR_MCACHE` exist to test the caches. `ZR_MCACHE=0` turns
off every entry. `ZR_MCACHE=verify` checks every hit against a fresh
lookup and stops at the first difference.

## Unwinding without unwind tables

zr does not use the platform's unwinder. Every compiled function
returns a `Value`, and the special value undef (`0x24`) means that an
unwind is pending. The task records the kind: a raise, a `break`, a
`return` or a `throw`.

After each call that can fail, the caller tests for undef. If it finds
undef, it goes to its landing block: a `rescue` reads the kind and
takes the exception, an `ensure` runs and then continues the unwind,
and any other frame returns undef to its own caller.

This design is portable. It works the same on aarch64 and on
WebAssembly, which has no unwinder that a program can use. The cost is
one compare and one branch after a call, and the backend lets the
branch read the flags of the compare directly.

A `break` or a `return` from a block gives its *home*: the frame that
it goes back to, by address and serial number. If that frame is gone,
the unwind becomes the `LocalJumpError` that CRuby raises. zr reads a
backtrace from the frame chain at the time of the raise.

## Safe points

Some work must wait until compiled code is at a known point: switching
threads, running POSIX signal handlers, running finalizers. Compiled
code reads a *poll word* at safe points: loop back edges, `next` and
`redo`, and the entry of a program's methods. A timer, a POSIX signal
or the collector sets the word. See
[Threads, fibers and ractors](threads-fibers-and-ractors.md).
