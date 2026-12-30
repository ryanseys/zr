# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "ivar lazy init push via getter" do
  # `@ivar = [] if @ivar.nil?` plus push-through-getter: a push
  # through the getter method adds String values to the ivar's Array.
  #
  # Coverage:
  #   - The canonical Rails-style `ActiveRecord::Base#errors`
  #     shape: lazy-init via nil guard, push via a sibling
  #     `add_error` method that calls `errors << "..."`.
  #   - Same shape with `self.<getter>` (explicit self-recv) so
  #     both the bare and self-prefixed call forms route to the
  #     ivar.

  class T_ivar_lazy_init_push_via_getter_Errors
    def list
      @list = [] if @list.nil?
      @list
    end

    def add(msg)
      list << msg
    end
  end

  class T_ivar_lazy_init_push_via_getter_ErrorsSelf
    def list
      @list = [] if @list.nil?
      @list
    end

    def add(msg)
      self.list << msg
    end
  end

  e = T_ivar_lazy_init_push_via_getter_Errors.new
  e.add("a")
  e.add("b")
  puts e.list.length
  puts e.list[0]
  puts e.list[1]

  es = T_ivar_lazy_init_push_via_getter_ErrorsSelf.new
  es.add("x")
  puts es.list[0]
end

part "ivar op assign bitwise and shift" do
  # Statement-form `@x OP= v` for the bitwise / shift / multiplicative
  # operators. Each one changes the ivar, so `@a &= 0x80` sets @a to
  # 128. Walks each operator that has an `OP=` form.

  class T_ivar_op_assign_bitwise_and_shift_C
    attr_reader :a
    def initialize; @a = 0xff; end
    def m_amp; @a &= 0x80; end
    def m_or;  @a |= 0x01; end
    def m_xor; @a ^= 0xff; end
    def m_lsh; @a <<= 1; end
    def m_rsh; @a >>= 1; end
    def m_mul; @a *= 2; end
  end

  c = T_ivar_op_assign_bitwise_and_shift_C.new; c.m_amp; puts "amp: #{c.a}"
  c = T_ivar_op_assign_bitwise_and_shift_C.new; c.m_or;  puts "or: #{c.a}"
  c = T_ivar_op_assign_bitwise_and_shift_C.new; c.m_xor; puts "xor: #{c.a}"
  c = T_ivar_op_assign_bitwise_and_shift_C.new; c.m_lsh; puts "lsh: #{c.a}"
  c = T_ivar_op_assign_bitwise_and_shift_C.new; c.m_rsh; puts "rsh: #{c.a}"
  c = T_ivar_op_assign_bitwise_and_shift_C.new; c.m_mul; puts "mul: #{c.a}"
end

part "multi assign ivar" do
  class T_multi_assign_ivar_A
    attr_reader :x
    def initialize; @x = 11; end
  end
  class T_multi_assign_ivar_B
    attr_reader :y
    def initialize; @y = 22; end
  end
  class T_multi_assign_ivar_C
    attr_reader :z
    def initialize; @z = 33; end
  end

  class T_multi_assign_ivar_Driver
    def self.load
      a = T_multi_assign_ivar_A.new
      b = T_multi_assign_ivar_B.new
      c = T_multi_assign_ivar_C.new
      return a, b, c
    end
  end

  class T_multi_assign_ivar_Holder
    def initialize
      @a, @b, @c = T_multi_assign_ivar_Driver.load
    end
    def show
      puts "a.x=#{@a.x} b.y=#{@b.y} c.z=#{@c.z}"
    end
  end

  h = T_multi_assign_ivar_Holder.new
  h.show
end
