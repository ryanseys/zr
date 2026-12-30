# Runtime layouts

This page lists the runtime's main values and objects, as
`lib/zr/runtime/kernel/` declares them. If this page and the declarations are
different, the declarations are correct. To learn how the collector and
dispatch use them, read
[Memory and the collector](../explanation/memory-and-the-collector.md)
and [Method dispatch and unwinding](../explanation/method-dispatch-and-unwinding.md).

## Values

A `Value` is a 64-bit word with CRuby's tagging (`lib/zr/runtime/kernel/value.rb`).

| Value | Encoding |
|---|---|
| `false` | `0x00` |
| `nil` | `0x04` |
| `true` | `0x14` |
| undef | `0x24`: Ruby code never sees it; it means that an unwind is pending |
| Integer (fixnum) | `n << 1 \| 1` |
| Float (flonum) | low bits `10`, CRuby's rotation |
| Symbol (static) | `id << 8 \| 0x0c` |
| any other object | a nonzero, 8-aligned pointer to a cell that starts with `RBasic` |

`nil.object_id` is 4 and `1.0.equal?(1.0)` is true, as in CRuby.

## The object header

```ruby
class RBasic < Layout
  attr_accessor :flags #: word
  attr_accessor :klass #: value
end
```

| Bits of `flags` | Meaning |
|---|---|
| 0-4 | the type (`T_MASK = 31`) |
| 5 | `FL_OLD`: an old object, whose stores need the write barrier |
| 10 | `FL_EXIVAR` |
| 11 | `FL_FREEZE` |
| 13 | `FL_SINGLETON` |
| 22-28 | the encoding index of a String (CRuby's ENCODING_SHIFT) |
| 32 | `FL_SHARED` of a String: its bytes are those of another String |
| 62 | `FL_ALLOCATED` |
| 63 | `SHAPED`: a plain object. Its other bits are in [Instance variables](#instance-variables) |

| Type | Number | Type | Number |
|---|---|---|---|
| `T_OBJECT` | 1 | `T_EXCEPTION` | 24 |
| `T_CLASS` | 2 | `T_CREF` | 25 |
| `T_MODULE` | 3 | `T_ENV` | 26 |
| `T_FLOAT` | 4 | `T_PROC` | 27 |
| `T_STRING` | 5 | `T_ICLASS` | 28 |
| `T_REGEXP` | 6 | `T_METHOD` | 29 |
| `T_ARRAY` | 7 | `T_FIBER` | 30 |
| `T_HASH` | 8 | `T_MATCH` | 13 |

## Objects

```ruby
class RString < Layout
  attr_reader :basic #: RBasic
  attr_accessor :len #: word
  attr_accessor :ptr #: ptr
  attr_accessor :capa #: word
end

class RArray < Layout
  attr_reader :basic #: RBasic
  attr_accessor :len #: word
  attr_accessor :capa #: word
  attr_accessor :ptr #: ptr
  attr_accessor :base #: ptr
end

class RHash < Layout
  attr_reader :basic #: RBasic
  attr_accessor :entries #: ptr
  attr_accessor :ifnone #: value
  attr_accessor :len #: u32
  attr_accessor :live #: u32
  attr_accessor :cap #: u32
  attr_accessor :first #: u32
  attr_accessor :iter #: u32
  attr_accessor :gen #: u32
end

class HEntry < Layout
  attr_accessor :key #: value
  attr_accessor :value #: value
  attr_accessor :hash #: word
end

class RObject < Layout
  attr_reader :basic #: RBasic
end

class RMatch < Layout
  attr_reader :basic #: RBasic
  attr_accessor :text #: value
  attr_accessor :regexp #: value
  attr_accessor :count #: i32
  attr_accessor :room #: i32
end

class RProc < Layout
  attr_reader :basic #: RBasic
  attr_accessor :fn #: ptr
  attr_accessor :meta #: ptr
  attr_accessor :env #: value
  attr_accessor :self #: value
  attr_accessor :cref #: value
  attr_accessor :blk #: value
  attr_accessor :home #: ptr
  attr_accessor :serial #: word
  attr_accessor :site #: word
  attr_accessor :ret_home #: ptr
  attr_accessor :ret_serial #: word
  attr_accessor :spread #: word
  attr_accessor :lambda #: word
  attr_accessor :passed #: word
end

class REnv < Layout
  attr_reader :basic #: RBasic
  attr_accessor :parent #: value
  attr_accessor :slots #: ptr
  attr_accessor :nslots #: word
  attr_accessor :names #: ptr
  attr_accessor :cell #: value
  attr_accessor :home #: ptr
end
```

- A String's bytes and an Array's elements stay in the object's cell
  while they fit, and move to a malloc block when they grow. `ptr`
  points to them in both cases.
- A long text is not copied. A frozen copy, a `dup`, the rest of a text
  and the text of a match point into the bytes of a frozen String, their
  `root`, and end where it ends (`SharedString` in
  `lib/zr/runtime/kernel/string.rb`). The first write to such a String
  gives it bytes of its own.
- A MatchData has the byte offsets of its groups after its header, two
  `i32` for each. A match that only `$~` has is written over by the next
  one of the same frame (`lib/zr/runtime/kernel/backref.rb`).
- The values of a plain object's instance variables follow its header.
- A Hash keeps its pairs in insertion order, in entries of 24 bytes. Up
  to three pairs, or eight in a Hash that starts with so many, are in the
  Hash's own cell. More of them are in one malloc block. From nine on, the
  block ends with an open-addressed index of four-byte words, two for each
  entry (`lib/zr/runtime/kernel/hash_table.rb`).

## Instance variables

A plain object has only the values in its cell, one word for each. The
upper half of its header has the number of its *shape*: the list of its
names, in the order in which the object got them
(`lib/zr/runtime/kernel/shape.rb`). Value `i` is at byte `16 + 8 * i`.

| Bits of a plain object's `flags` | Meaning |
|---|---|
| 0-20 | the type and the flags, as in the table above |
| 24-27 | the slot size that ruby gives the object, which selects the size of the cell |
| 32-53 | the number of the shape |
| 54-60 | the number of values in the cell |
| 61 | `FL_BESIDE`: the object has a table too |
| 62 | `FL_ALLOCATED` |
| 63 | `SHAPED` |

```ruby
class Shape < Layout
  attr_accessor :names #: word
  attr_accessor :name #: i32
  attr_accessor :parent #: i32
  attr_accessor :shown #: i32
  attr_accessor :link #: i32
end
```

A shape is its parent and one more name. It says nothing about the class
or the cell, so objects of different classes can have the same shape. A
class remembers how many instance variables its objects had, and gives
the next object a cell with room for as many. A value for which the cell
has no room goes into a table of `(id, value)` entries outside the heap.
Every other type of object keeps all its instance variables in such a
table, except a class and a module, which have it in their `ClassExt`.

An instance of a Struct or Data class (`T_STRUCT`) has the same layout,
and its members are its first values (`lib/zr/runtime/kernel/struct.rb`).
A new instance has all of them, nil until something sets one. They have
their positions as names (`"0"`, `"1"`), which no program can read, so
all struct classes share the same shapes. The class has the header for
its next instances (`ClassExt.obj_flags`) and the number of the members
(`ClassExt.nmembers`). The members after the 30th are the first entries
of the table.

## Cell sizes

The heap has cells of 32, 64, 128 and 256 bytes. Each size has its own
arenas of 8,192 cells, aligned to 4 MiB. An allocation uses the
smallest size that contains the object and its contents.

| In a cell of | A String contains | An Array contains |
|---|---|---|
| 64 bytes | 23 bytes | 2 elements |
| 128 bytes | 87 bytes | 10 elements |
| 256 bytes | 215 bytes | 26 elements |

## The frame record

Every compiled Ruby function keeps one record in its machine frame:

```ruby
class Frame < Layout
  attr_accessor :prev #: ptr
  attr_accessor :meta #: ptr
  attr_accessor :line #: word
  attr_accessor :self #: value
  attr_accessor :cref #: value
  attr_accessor :blk #: value
  attr_accessor :entry #: ptr
  attr_accessor :defined #: value
  attr_accessor :serial #: word
  attr_accessor :live #: word
  attr_accessor :svars #: value
end
```

Slots for Values follow the header: locals, the staging slots of sends,
and the slots of the prologue. After them come the doubles of the locals
that can hold one: while such a local is a plain double, its own slot
contains `undef`. The task's `top` points at the newest record, and
`prev` links each record to its caller's.

| Field | Contains |
|---|---|
| `meta` | the `FrameMeta`: name, owner, file, kind, parameters |
| `line` | the current line, for backtraces |
| `entry` | the method entry the call came through, or 0 |
| `defined` | the ancestor chain node the method was found on |
| `live` | the slots that hold a Value at this call: the low bit is 1, and the bit n + 1 is set for the slot n. For a record with more than 62 slots, the low bit is 0, and the other bits are the number of slots |
| `serial` | 0 until the frame makes a block; then a number that makes this frame different from a later frame at the same address |
| `svars` | nil, the MatchData of `$~`, or the pair of `$~` and `$_` once `$_` is written |

## Method entries and inline caches

```ruby
class MEntry < Layout
  attr_accessor :mid #: u32
  attr_accessor :orig #: u32
  attr_accessor :fn #: ptr
  attr_accessor :arity #: word
  attr_accessor :kind #: u32
  attr_accessor :vis #: u32
  attr_accessor :meta #: ptr
  attr_accessor :cref #: value
  attr_accessor :from #: value
  attr_reader :ivar #: IvarCache
  attr_accessor :direct #: ptr
  attr_accessor :body #: ptr
  attr_accessor :label #: ptr
  attr_accessor :takes #: u32
  attr_accessor :core #: u32
  attr_accessor :cover #: u32
  attr_accessor :concealed #: u32
  attr_accessor :imported #: u32
  attr_accessor :using #: u32
end

class CallCache < Layout
  attr_accessor :klass #: value
  attr_accessor :entry #: ptr
  attr_accessor :found #: value
  attr_accessor :fn #: ptr
  attr_accessor :form #: word
  attr_reader :place #: IvarCache
  attr_accessor :more #: ptr
  attr_accessor :link #: ptr
end

class SelfCache < Layout
  attr_accessor :shape #: i32
  attr_accessor :used #: i32
end

class SelfIvar < Layout
  attr_accessor :offset #: i32
  attr_accessor :id #: i32
end

class IvarStore < Layout
  attr_accessor :flags #: word
  attr_accessor :delta #: word
  attr_accessor :offset #: word
end
```

A compiled method takes `(recv, argc, argv, entry, blk, found)`, and its
direct entry `(recv, cc, blk, a1, ..., an)`, with undef for each optional
argument that a call does not give. `takes` has the fewest and the most
arguments that the direct entry takes. A builtin takes
`(recv, argc, argv, cref, blk)`. Each send site owns one `CallCache`
entry: its inline cache. `place` has the function that a site with a
fixed number of arguments calls, or for an accessor's form the shape and
the place of the value in the object. `more` points to three more, which
the kernel makes when a second class comes to the site. `link` puts the
entry in the list of the filled ones, which a change to any method
empties.

A function has one `SelfCache` for the instance variables of its self,
with one `SelfIvar` for each name. `shape` is the upper half of the
header of the last self, and `offset` the place of the value in an
object of that shape. A run of writes in an `initialize` has an
`IvarStore`: the header before the writes, and what the writes add to
it.
