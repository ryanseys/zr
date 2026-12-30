# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "gc save double in new" do
  class T_gc_save_double_in_new_GcSaveDoubleInNew
    def initialize(path)
      data = [1, 2, 3]
      @x = data
    end

    def step
      @x.length
    end
  end

  o = T_gc_save_double_in_new_GcSaveDoubleInNew.new("a")
  puts o.step
end

part "initialize void wrapper gc save" do
  # A subclass calls a parent `initialize` through `super`. The parent
  # body has a String local and an early bare `return` (as in
  # `return if x.nil?`). Both calls to `new` work.

  class T_initialize_void_wrapper_gc_save_Base
    attr_reader :extra
    def initialize(skip)
      note = "base"
      if skip
        return        # bare `return` from initialize
      end
      @extra = note
    end
  end

  class T_initialize_void_wrapper_gc_save_Child < T_initialize_void_wrapper_gc_save_Base
    def initialize
      super(false)    # calls the parent's initialize
    end
  end

  # Keep both T_initialize_void_wrapper_gc_save_Child objects in an Array.
  all = [T_initialize_void_wrapper_gc_save_Child.new, T_initialize_void_wrapper_gc_save_Child.new]
  puts all.length          # 2
end

part "value type constructor arg gc root" do
  class T_value_type_constructor_arg_gc_root_NameTag
    attr_reader :present, :text

    def initialize(present, text)
      @present = present
      @text = text
    end
  end

  class T_value_type_constructor_arg_gc_root_Payload
  end

  class T_value_type_constructor_arg_gc_root_Wrapper
    attr_reader :tag, :payload

    def initialize(tag, payload)
      @tag = tag
      @payload = payload
    end

    def self.for_tag(tag)
      junk = []
      i = 0
      while i < 50
        junk << "junk" + i.to_s
        i = i + 1
      end

      T_value_type_constructor_arg_gc_root_Wrapper.new(tag, T_value_type_constructor_arg_gc_root_Payload.new)
    end
  end

  wrapper = nil
  i = 0
  while i < 2000
    wrapper = T_value_type_constructor_arg_gc_root_Wrapper.for_tag(T_value_type_constructor_arg_gc_root_NameTag.new(1, "label" + i.to_s))
    i = i + 1
  end

  puts wrapper.tag.text
end

part "volatile discarded at call" do
  # A top-level begin/rescue around a call that passes a top-level
  # local Hash. The call reads the Hash and returns its value.

  class T_volatile_discarded_at_call_M
    def self.read(env)
      env["k"]
    end
  end

  env = { "k" => "v" }
  begin
    puts T_volatile_discarded_at_call_M.read(env)
  rescue
    puts "rescued"
  end
end
