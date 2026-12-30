module Zr::Kern
  # The layout of a plain object: its header, and then the values of its
  # instance variables, one word each. The names are not in the object. The
  # upper half of the header has the number of the object's *shape*, which
  # is the list of the names in the order in which the object got them.
  # Objects that got the same names in the same order have the same shape,
  # whatever their class and the size of their cell. The name is CRuby's,
  # whose objects have shapes too.
  #
  # The shapes are a tree. A shape is its parent plus one name, and the
  # shape of an object with no instance variable is the root.
  #
  # A function that reads or writes `@name` keeps the last shape that it
  # saw and the place of each value in an object of that shape (SelfCache).
  # It compares one word of the object with one word of the cache, and
  # loads the value (`Zr::Lower::Function::Ivars`). A run of writes in an
  # `initialize` keeps the header before the writes and the change that
  # they make to it (IvarStore), so a new object gets all its values with
  # one comparison too.
  #
  # A cell has room for a fixed number of values (zr_slot_room). A class
  # gives a new object a cell for as many values as its objects had until
  # now (zr_class_saw_ivars). A value for which there is no room goes into
  # the table next to the arena, where each other type of object has all its
  # instance variables (zr_exivar_tab). It comes after the values in the
  # cell, so an object that has such a table gets no more values in its
  # cell.
  #
  # Four types have this layout: T_OBJECT, T_STRUCT, whose first values are
  # its members (struct.rb), and the T_RATIONAL and T_COMPLEX that the core
  # makes of a plain object. The header of each has SHAPED, the sign of the
  # word, and no other type has it. From its highest bit, the header of such
  # an object is:
  #
  #   63      SHAPED
  #   62      FL_ALLOCATED, as in each cell
  #   61      FL_BESIDE: the object has a table too (FL_EXIVAR)
  #   54-60   the number of values in the cell
  #   32-53   the number of the shape
  #   24-27   the slot, which gives the size of the cell (zr_slot_class)
  #   0-20    the type and the flags of each object
  class RObject < Layout
    attr_reader :basic #: RBasic
  end

  SHAPED = 0 - (1 << 63)
  # The same as FL_EXIVAR, for an object with this layout. A cache compares
  # only the upper half of the header, so with this bit there, a name that
  # is not in the cell of an object with a table is not taken as unset.
  FL_BESIDE = 1 << 61
  SHAPE_LEN_SHIFT = 54
  SHAPE_LEN_MASK = 127
  SHAPE_ROW_SHIFT = 32
  SHAPE_ROW_MASK = 4194303
  OBJ_SLOT_SHIFT = 24
  OBJ_SLOT_MASK = 15 << 24
  # The place of an instance variable that an object does not have
  # (zr_ivar_place).
  IVAR_UNSET = 1
  # The number of shapes that a program can make, as SHAPE_BUFFER_SIZE in
  # CRuby. After the last one, a new name goes into the object's table.
  SHAPES_MAX = 524288
  SHAPES_FIRST = 512

  # One shape: the `name` that it adds to the shape `parent`, both numbers.
  # `names` has bit `id & 63` for each of its names, its ancestors' too, so a
  # clear bit shows with no walk that the shape does not have a name. `shown`
  # counts the names that a program can see. `link` is the next shape of the
  # same bin.
  class Shape < Layout
    attr_accessor :names #: word
    attr_accessor :name #: i32
    attr_accessor :parent #: i32
    attr_accessor :shown #: i32
    attr_accessor :link #: i32
  end

  # The table of all shapes. Row 0 is the root. `bins` has the first shape
  # of each bin, by the parent and the name, `nbins` of them, 4 bytes each.
  class Shapes < Layout
    attr_accessor :rows #: ptr
    attr_accessor :len #: word
    attr_accessor :cap #: word
    attr_accessor :bins #: ptr
    attr_accessor :nbins #: word
  end

  #: () -> ptr
  def zr_shapes
    Machine.static(:shapes, Shapes.size)
  end

  #: (word) -> ptr
  def zr_shape_at(row)
    Shapes[zr_shapes()].rows + (row * Shape.size)
  end

  # The number of the shape in the header `flags`.
  #: (word) -> word
  def zr_shape_row(flags)
    (flags >> SHAPE_ROW_SHIFT) & SHAPE_ROW_MASK
  end

  # The number of values in the cell of an object with the header `flags`.
  #: (word) -> word
  def zr_shape_len(flags)
    (flags >> SHAPE_LEN_SHIFT) & SHAPE_LEN_MASK
  end

  # The place of the value of `id` among the values in the cell of an
  # object with the header `flags`, or -1.
  #: (word, word) -> word
  def zr_shape_index(flags, id)
    i = zr_shape_len(flags)
    if i == 0
      return 0 - 1
    end
    rows = Shapes[zr_shapes()].rows
    at = rows + (zr_shape_row(flags) * Shape.size)
    if (Shape[at].names & zr_ivtab_name_bit(id)) == 0
      return 0 - 1
    end
    while i > 0
      i -= 1
      if Machine.u32(Shape[at].name) == id
        return i
      end
      at = rows + (Machine.u32(Shape[at].parent) * Shape.size)
    end
    0 - 1
  end

  # What a cache keeps as the place of the instance variable `id` in an
  # object with the header `flags`: the bytes from the object to its value,
  # IVAR_UNSET when the object does not have it, or 0 when only the object's
  # table can tell.
  #: (word, word) -> word
  def zr_ivar_place(flags, id)
    i = zr_shape_index(flags, id)
    if i >= 0
      return RObject.size + (i * 8)
    end
    (flags & FL_BESIDE) == 0 ? IVAR_UNSET : 0
  end

  # Writes the names of the values in the cell of an object with the header
  # `flags` to `ids`, one word each. Returns their number.
  #: (word, ptr) -> word
  def zr_shape_ids(flags, ids)
    n = zr_shape_len(flags)
    row = zr_shape_row(flags)
    i = n
    while i > 0
      i -= 1
      at = zr_shape_at(row)
      Machine.store64(ids + (i * 8), 0, Machine.u32(Shape[at].name))
      row = Machine.u32(Shape[at].parent)
    end
    n
  end

  # The bin of the shape that adds `id` to the shape `parent`.
  #: (ptr, word, word) -> ptr
  def zr_shape_bin(s, parent, id)
    h = Machine.mul_wrap((parent << 32) | id, 0 - 7046029254386353131)
    Shapes[s].bins + (((h >> 40) & (Shapes[s].nbins - 1)) * 4)
  end

  # The number of the shape that adds `id` to the shape `parent`, made on the
  # first use. Returns 0 when there is no room for one more shape.
  #: (word, word) -> word
  def zr_shape_child(parent, id)
    s = zr_shapes()
    if Shapes[s].len == Shapes[s].cap
      zr_shapes_grow(s)
    end
    bin = zr_shape_bin(s, parent, id)
    row = Machine.u32(Machine.load32(bin, 0))
    while row != 0
      at = zr_shape_at(row)
      if Machine.u32(Shape[at].parent) == parent && Machine.u32(Shape[at].name) == id
        return row
      end
      row = Machine.u32(Shape[at].link)
    end
    row = Shapes[s].len
    if row == SHAPES_MAX
      return 0
    end
    from = zr_shape_at(parent)
    at = zr_shape_at(row)
    Shape[at].names = Shape[from].names | zr_ivtab_name_bit(id)
    Shape[at].name = Machine.i32(id)
    Shape[at].parent = Machine.i32(parent)
    Shape[at].shown = Machine.i32(Machine.u32(Shape[from].shown) + (zr_ivar_id_visible_p(id) ? 1 : 0))
    Shape[at].link = Machine.load32(bin, 0)
    Machine.store32(bin, 0, Machine.i32(row))
    Shapes[s].len = row + 1
    row
  end

  # Doubles the table, or makes it with the root in it. It has two bins for
  # each row. A full table of SHAPES_MAX rows stays as it is.
  #: (ptr) -> void
  def zr_shapes_grow(s)
    n = Shapes[s].len
    if n == SHAPES_MAX
      return
    end
    cap = n == 0 ? SHAPES_FIRST : n * 2
    rows = zr_xmalloc(cap * Shape.size)
    if n == 0
      Libc.memset(rows, Machine.i32(0), Shape.size)
      n = 1
    else
      zr_memcpy(rows, Shapes[s].rows, n * Shape.size)
      zr_xfree(Shapes[s].rows)
      zr_xfree(Shapes[s].bins)
    end
    nbins = cap * 2
    bins = zr_xmalloc(nbins * 4)
    Libc.memset(bins, Machine.i32(0), nbins * 4)
    Shapes[s].rows = rows
    Shapes[s].cap = cap
    Shapes[s].bins = bins
    Shapes[s].nbins = nbins
    Shapes[s].len = n
    i = 1
    while i < n
      at = rows + (i * Shape.size)
      bin = zr_shape_bin(s, Machine.u32(Shape[at].parent), Machine.u32(Shape[at].name))
      Shape[at].link = Machine.load32(bin, 0)
      Machine.store32(bin, 0, Machine.i32(i))
      i += 1
    end
  end

  # The sizes of ruby's slots are 32, 40, 64, 80, 96, 128, 160, 256, 512,
  # 640, 768 and 1024 bytes. Each has room for a header of 16 bytes and
  # these numbers of values. A class's objects are in the smallest slot that
  # has room for the values that the class expects (rb_obj_embedded_size).
  # ObjectSpace.dump shows whether the values of an object are in its slot,
  # so the header keeps the slot that ruby gives the object.
  SLOT_LAST = 11

  #: (word) -> word
  def zr_slot_fields(slot)
    Machine.u8(Machine.load8(Machine.bytes("\x02\x03\x06\x08\x0a\x0e\x12\x1e\x3e\x4e\x5e\x7e") + slot, 0))
  end

  # The size class of the cell for an object in ruby's `slot`: the smallest
  # one with room for as many values, or the largest one. Slot 0 is the
  # last digit.
  SLOT_CLASSES = 0x3333_3322_2110

  #: (word) -> word
  def zr_slot_class(slot)
    (SLOT_CLASSES >> (slot * 4)) & 15
  end

  # The number of values for which that cell has room.
  #: (word) -> word
  def zr_slot_room(slot)
    ((CELL_MIN << zr_slot_class(slot)) - RObject.size) >> 3
  end

  # The first slot that has room in ruby for the instance variables that a
  # program can see (`shown`), and in its cell here for all (`fields`), or
  # the last slot.
  #: (word, word) -> word
  def zr_slot_for(fields, shown)
    slot = 0
    while slot < SLOT_LAST && (zr_slot_fields(slot) < shown || zr_slot_room(slot) < fields)
      slot += 1
    end
    slot
  end

  # The slot in the header `flags`.
  #: (word) -> word
  def zr_obj_slot(flags)
    (flags >> OBJ_SLOT_SHIFT) & 15
  end

  # Makes an instance of `klass`, with no value yet, in a cell with room for
  # the values that the class expects.
  #: (value) -> value
  def zr_obj_alloc(klass)
    flags = ClassExt[RClass[klass].ext].obj_flags
    zr_alloc_in(flags, klass, zr_slot_class(zr_obj_slot(flags)))
  end

  # The same, for an object of the type `type`, one that has the layout of
  # a plain object.
  #: (word, value) -> value
  def zr_obj_alloc_as(type, klass)
    flags = ClassExt[RClass[klass].ext].obj_flags
    zr_alloc_in((flags & (0 - T_MASK - 1)) | type, klass, zr_slot_class(zr_obj_slot(flags)))
  end

  # The Rational `num / den` of the class `klass`, reduced, `den` above
  # zero.
  #: (value, value, value) -> value
  def zr_rational_made(klass, num, den)
    zr_number_made(klass, T_RATIONAL, Machine.id(:__num__), num, Machine.id(:__den__), den)
  end

  #: (value, value, value) -> value
  def zr_complex_made(klass, real, imag)
    zr_number_made(klass, T_COMPLEX, Machine.id(:__real__), real, Machine.id(:__imag__), imag)
  end

  # A frozen number of two parts, which are hidden instance variables. It
  # has the layout of a plain object, and the type that C reads
  # (RB_TYPE_P), as date's and bigdecimal's do.
  #: (value, word, word, value, word, value) -> value
  def zr_number_made(klass, type, a, x, b, y)
    r = zr_class_build(klass)
    RBasic[r].flags = (RBasic[r].flags & (0 - T_MASK - 1)) | type
    zr_ivar_add(r, a, x)
    zr_ivar_add(r, b, y)
    RBasic[r].flags = RBasic[r].flags | FL_FREEZE
    r
  end

  # Gives the header of `ext`'s next objects the slot for the number of
  # instance variables that the class expects.
  #: (ptr) -> void
  def zr_class_expect(ext)
    slot = zr_slot_for(ClassExt[ext].fields, ClassExt[ext].shown)
    ClassExt[ext].obj_flags = (ClassExt[ext].obj_flags & (0 - OBJ_SLOT_MASK - 1)) | (slot << OBJ_SLOT_SHIFT)
  end

  # Gives the class of `ext` the same objects as the class of `from` has.
  #: (ptr, ptr) -> void
  def zr_class_expect_as(ext, from)
    ClassExt[ext].fields = ClassExt[from].fields
    ClassExt[ext].shown = ClassExt[from].shown
    ClassExt[ext].obj_flags = ClassExt[from].obj_flags
    ClassExt[ext].nmembers = ClassExt[from].nmembers
  end

  # `o` now has `fields` instance variables, `shown` of them a program's.
  # The next objects of its class get room for as many, as with CRuby's
  # RCLASS_SET_MAX_IV_COUNT. One plain object with many of them does not
  # make each Object.new larger.
  #: (value, word, word) -> void
  def zr_class_saw_ivars(o, fields, shown)
    klass = zr_real_class(o)
    ext = RClass[klass].ext
    if (fields <= ClassExt[ext].fields && shown <= ClassExt[ext].shown) || klass == zr_global(G_OBJECT) || klass == zr_global(G_BASIC_OBJECT)
      return
    end
    if fields > ClassExt[ext].fields
      ClassExt[ext].fields = fields
    end
    if shown > ClassExt[ext].shown
      ClassExt[ext].shown = shown
    end
    zr_class_expect(ext)
  end

  # `def initialize` in `klass` that writes `n` instance variables: the
  # class's next plain objects get room for them and for those that its
  # superclass's objects get, as vm_define_method sets max_iv_count from
  # rb_estimate_iv_count. It replaces what the class learned before. A
  # module, Object, and a class whose objects are not plain keep theirs.
  #: (value, word) -> value
  def zr_class_estimate_ivars(klass, n)
    if zr_type(klass) != T_CLASS || klass == zr_global(G_OBJECT)
      return Machine.value(QNIL)
    end
    kind = zr_alloc_kind(klass)
    if kind != ALLOC_OBJECT && kind != ALLOC_STRUCT
      return Machine.value(QNIL)
    end
    ext = RClass[klass].ext
    fields = n + ClassExt[ext].nmembers
    shown = n
    sup = zr_real_superclass(klass)
    if sup != QNIL
      from = RClass[sup].ext
      fields += ClassExt[from].fields - ClassExt[from].nmembers
      shown += ClassExt[from].shown
    end
    ClassExt[ext].fields = fields
    ClassExt[ext].shown = shown
    zr_class_expect(ext)
    Machine.value(QNIL)
  end

  # The address of value `i` in the cell of `o`.
  #: (value, word) -> ptr
  def zr_obj_field(o, i)
    Machine.ptr(o) + RObject.size + (i * 8)
  end

  # The number of instance variables of `o` that a program can see, of an
  # object with this layout.
  #: (value) -> word
  def zr_obj_shown(o)
    flags = RBasic[o].flags
    n = zr_shape_len(flags) == 0 ? 0 : Machine.u32(Shape[zr_shape_at(zr_shape_row(flags))].shown)
    if (flags & FL_EXIVAR) != 0
      n += zr_ivtab_visible_len(zr_exivar_tab(o))
    end
    n
  end

  # Whether ruby keeps the instance variables of `o` in its slot.
  #: (value) -> bool
  def zr_obj_embedded_p(o)
    zr_obj_shown(o) <= zr_slot_fields(zr_obj_slot(RBasic[o].flags))
  end

  # Gives `o` a value for `id`, which it does not have yet, in its cell.
  # Returns false when it must go into the table: the cell is full, the
  # object already has a table, or there are too many shapes.
  #: (value, word, value) -> bool
  def zr_obj_field_add(o, id, v)
    flags = RBasic[o].flags
    n = zr_shape_len(flags)
    if (flags & FL_EXIVAR) != 0 || n >= zr_slot_room(zr_obj_slot(flags))
      return false
    end
    row = zr_shape_row(flags)
    child = zr_shape_child(row, id)
    if child == 0
      return false
    end
    Machine.store64(zr_obj_field(o, n), 0, Machine.word(v))
    RBasic[o].flags = flags + ((child - row) << SHAPE_ROW_SHIFT) + (1 << SHAPE_LEN_SHIFT)
    zr_write_barrier(o, v)
    true
  end

  # The address of the value of the instance variable `id` of `v`, or 0
  # when it has none.
  #: (value, word) -> ptr
  def zr_ivar_at(v, id)
    if zr_special_p(v)
      return 0
    end
    flags = RBasic[v].flags
    if flags < 0
      i = zr_shape_index(flags, id)
      if i >= 0
        return zr_obj_field(v, i)
      end
    end
    t = zr_ivtab(v)
    if t == 0
      return 0
    end
    e = zr_ivtab_row(t, id)
    e == 0 ? Machine.ptr(0) : Machine.ptr(e + 8)
  end

  # Sets the instance variable `id` of `v`, which is not a special constant,
  # with no check of what a program may write.
  #: (value, word, value) -> void
  def zr_ivar_put(v, id, x)
    at = zr_ivar_at(v, id)
    if at == 0
      zr_ivar_add(v, id, x)
    else
      Machine.store64(at, 0, Machine.word(x))
      zr_write_barrier(v, x)
    end
  end

  # The same for an instance variable that `v` does not have yet.
  #: (value, word, value) -> void
  def zr_ivar_add(v, id, x)
    flags = RBasic[v].flags
    if flags < 0
      beside = (flags & FL_EXIVAR) == 0 ? 0 : IvTab[zr_exivar_tab(v)].len
      zr_class_saw_ivars(v, zr_shape_len(flags) + beside + 1, zr_obj_shown(v) + (zr_ivar_id_visible_p(id) ? 1 : 0))
      if zr_obj_field_add(v, id, x)
        return
      end
    end
    zr_ivtab_append(zr_ivtab_for_write(v), id, x)
    zr_write_barrier(v, x)
  end

  # Removes the instance variable `id` of `v`, whose value is at `at`. The
  # others keep their order.
  #: (value, word, ptr) -> void
  def zr_ivar_remove(v, id, at)
    flags = RBasic[v].flags
    if flags < 0
      i = zr_shape_index(flags, id)
      if i >= 0 && i == zr_shape_len(flags) - 1 && (flags & FL_EXIVAR) == 0
        # The last one: the parent's shape has all the others.
        row = zr_shape_row(flags)
        parent = Machine.u32(Shape[zr_shape_at(row)].parent)
        RBasic[v].flags = flags - ((row - parent) << SHAPE_ROW_SHIFT) - (1 << SHAPE_LEN_SHIFT)
      else
        zr_obj_reshape(v, id)
      end
      return
    end
    t = zr_ivtab(v)
    e = at - 8
    last = IvTab[t].rows + ((IvTab[t].len - 1) * IvEntry.size)
    if e != last
      zr_memmove(e, e + IvEntry.size, last - e)
    end
    IvTab[t].len = IvTab[t].len - 1
  end

  # Gives the object `o` all its instance variables again without `gone`,
  # from an object with none. So they go back into the cell when there is
  # room, as CRuby's shape goes back to an embedded one.
  #: (value, word) -> void
  def zr_obj_reshape(o, gone)
    ids = Machine.slot(1016)
    n = zr_shape_ids(RBasic[o].flags, ids)
    t = (RBasic[o].flags & FL_EXIVAR) == 0 ? Machine.ptr(0) : zr_exivar_tab(o)
    beside = t == 0 ? 0 : IvTab[t].len
    # No collection can run before each value is back in the object.
    pairs = zr_xmalloc((n + beside) * IvEntry.size)
    i = 0
    while i < n
      e = pairs + (i * IvEntry.size)
      IvEntry[e].id = Machine.load64(ids + (i * 8), 0)
      IvEntry[e].value = Machine.value(Machine.load64(zr_obj_field(o, i), 0))
      i += 1
    end
    if t != 0
      zr_memcpy(pairs + (n * IvEntry.size), IvTab[t].rows, beside * IvEntry.size)
      zr_exivar_free(o)
    end
    RBasic[o].flags = (RBasic[o].flags & ((1 << SHAPE_ROW_SHIFT) - 1 - FL_EXIVAR)) | FL_ALLOCATED | SHAPED
    i = 0
    while i < n + beside
      e = pairs + (i * IvEntry.size)
      if IvEntry[e].id != gone
        zr_ivar_add(o, IvEntry[e].id, IvEntry[e].value)
      end
      i += 1
    end
    zr_xfree(pairs)
  end

  # Gives the new object `copy` the instance variables of `orig`, which has
  # the same layout. The members of a struct stay with the original, and so
  # does what zr_ivar_stays_p names.
  #: (value, value) -> void
  def zr_obj_ivars_copy(copy, orig)
    flags = RBasic[orig].flags
    n = zr_shape_len(flags)
    # A new struct has its members, and nothing else.
    first = zr_shape_len(RBasic[copy].flags)
    if first == 0 && n <= zr_slot_room(zr_obj_slot(RBasic[copy].flags)) &&
       zr_shape_index(flags, Machine.id(:__object_id__)) < 0 && zr_shape_index(flags, Machine.id(:__built__)) < 0 &&
       zr_shape_index(flags, Machine.id(:__table__)) < 0
      zr_memcpy(zr_obj_field(copy, 0), zr_obj_field(orig, 0), n * 8)
      shape = flags & ((SHAPE_LEN_MASK << SHAPE_LEN_SHIFT) | (SHAPE_ROW_MASK << SHAPE_ROW_SHIFT))
      RBasic[copy].flags = RBasic[copy].flags | shape
      zr_write_barrier_all(copy)
    else
      ids = Machine.slot(1016)
      zr_shape_ids(flags, ids)
      i = first
      while i < n
        zr_ivar_copy(copy, Machine.load64(ids + (i * 8), 0), Machine.value(Machine.load64(zr_obj_field(orig, i), 0)))
        i += 1
      end
    end
    if (flags & FL_EXIVAR) != 0
      t = zr_exivar_tab(orig)
      i = (RBasic[copy].flags & FL_EXIVAR) == 0 ? 0 : IvTab[zr_exivar_tab(copy)].len
      while i < IvTab[t].len
        e = IvTab[t].rows + (i * IvEntry.size)
        zr_ivar_copy(copy, IvEntry[e].id, IvEntry[e].value)
        i += 1
      end
    end
  end

  #: (value, word, value) -> void
  def zr_ivar_copy(copy, id, v)
    if !zr_ivar_stays_p(id)
      zr_ivar_add(copy, id, v)
    end
  end

  # Whether the hidden instance variable `id` stays with the original when
  # its object is copied: the object id, the mark that a core class puts on
  # an object that it built, and the table of a Set, whose copy starts empty.
  #: (word) -> bool
  def zr_ivar_stays_p(id)
    id == Machine.id(:__object_id__) || id == Machine.id(:__built__) || id == Machine.id(:__table__)
  end

  # Adds the names of the instance variables of `v` to the Array `out`, as
  # Symbols, in the order in which `v` got them. `all` adds the runtime's
  # hidden ones too, but not the object id.
  #: (value, value, bool) -> void
  def zr_ivar_names(v, out, all)
    if zr_special_p(v)
      return
    end
    flags = RBasic[v].flags
    if flags < 0
      ids = Machine.slot(1016)
      n = zr_shape_ids(flags, ids)
      i = 0
      while i < n
        zr_ivar_name_push(out, Machine.load64(ids + (i * 8), 0), all)
        i += 1
      end
    end
    t = zr_ivtab(v)
    if t != 0
      i = 0
      while i < IvTab[t].len
        zr_ivar_name_push(out, IvEntry[IvTab[t].rows + (i * IvEntry.size)].id, all)
        i += 1
      end
    end
  end

  #: (value, word, bool) -> void
  def zr_ivar_name_push(out, id, all)
    if all ? id != Machine.id(:__object_id__) : zr_ivar_id_visible_p(id)
      zr_ary_push(out, zr_sym(id))
    end
  end

  # The value of the instance variable `id` of the object `o`, through the
  # cache `ic` that this place in the kernel has.
  #: (value, word, ptr) -> value
  def zr_field_get(o, id, ic)
    if !zr_special_p(o) && RBasic[o].flags >> SHAPE_ROW_SHIFT == Machine.sword(IvarCache[ic].shape)
      Machine.value(Machine.load64(Machine.ptr(o) + Machine.u32(IvarCache[ic].offset), 0))
    else
      zr_ivar_get_cached(o, id, ic)
    end
  end

  inline :zr_field_get
end
