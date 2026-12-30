# frozen_string_literal: true
# zr-test: runtime

require "test_helper"
require_relative "../support/c_ext"

# What a C function gives back to the C API function that called it for an
# extension (kernel/capi/control.rb, thread.rb, st.rb): a word of C's,
# which is a count or an address as often as a VALUE. A word that is
# undef's is no unwind, and one that is no object is no root for a
# collection. A raise out of the function goes on in the caller. Each
# program gives ruby's output.
class CExtResultsTest < Minitest::Test
  SOURCE = <<~C
    #include <ruby.h>
    #include <ruby/st.h>
    #include <ruby/thread.h>

    static VALUE word(VALUE n) { return n; }
    static VALUE raises(VALUE n) { rb_raise(rb_eArgError, "no word"); return n; }
    static VALUE collects(VALUE unused) { rb_gc_start(); return Qnil; }
    static VALUE rescued(VALUE n, VALUE error) { return n; }

    static VALUE w_ensure(VALUE self, VALUE n) { return SIZET2NUM(rb_ensure(word, NUM2SIZET(n), collects, Qnil)); }
    static VALUE w_protect(VALUE self, VALUE n) {
      int state = 1;
      size_t r = rb_protect(word, NUM2SIZET(n), &state);
      return state == 0 ? SIZET2NUM(r) : Qnil;
    }
    static VALUE w_body(VALUE self, VALUE n) { return SIZET2NUM(rb_rescue(word, NUM2SIZET(n), rescued, 0)); }
    static VALUE w_rescue(VALUE self, VALUE n) { return SIZET2NUM(rb_rescue(raises, 0, rescued, NUM2SIZET(n))); }
    static VALUE w_mutex(VALUE self, VALUE n) {
      return SIZET2NUM(rb_mutex_synchronize(rb_const_get(self, rb_intern("LOCK")), word, NUM2SIZET(n)));
    }

    static void *count(void *n) { return n; }
    static void *collect(void *n) { rb_gc_start(); return NULL; }
    static void *back(void *n) {
      void *r = rb_thread_call_with_gvl(count, n);
      rb_thread_call_with_gvl(collect, NULL);
      return r;
    }
    static VALUE w_without(VALUE self, VALUE n) {
      return SIZET2NUM((size_t)rb_thread_call_without_gvl(count, (void *)NUM2SIZET(n), RUBY_UBF_IO, NULL));
    }
    static VALUE w_with(VALUE self, VALUE n) {
      return SIZET2NUM((size_t)rb_thread_call_without_gvl(back, (void *)NUM2SIZET(n), RUBY_UBF_IO, NULL));
    }
    static VALUE w_held(VALUE self, VALUE n) {
      return SIZET2NUM((size_t)rb_thread_call_with_gvl(count, (void *)NUM2SIZET(n)));
    }

    /* The error that rb_protect caught stays: rb_errinfo gives it. */
    static VALUE w_left(VALUE self) {
      int state;
      rb_protect(raises, 0, &state);
      return rb_errinfo();
    }
    static VALUE w_again(VALUE self) {
      int state;
      rb_protect(raises, 0, &state);
      rb_jump_tag(state);
    }
    static VALUE w_errinfo(VALUE self) { return rb_errinfo(); }
    static VALUE w_clear(VALUE self) { rb_set_errinfo(Qnil); return Qnil; }
    static VALUE w_ensured(VALUE self) { return rb_ensure(raises, 0, w_errinfo, self); }

    /* A table whose type raises for some keys. */
    static int differs(st_data_t a, st_data_t b) {
      if (a == 9 || b == 9) rb_raise(rb_eArgError, "9 equals nothing");
      return a != b;
    }
    static st_index_t hash(st_data_t key) {
      if (key == 7) rb_raise(rb_eArgError, "7 has no hash");
      return key % 8;
    }
    static const struct st_hash_type picky = {differs, hash};
    static st_table *table;
    static VALUE w_store(VALUE self, VALUE key) { return INT2NUM(st_insert(table, NUM2SIZET(key), 1)); }
    static VALUE w_stored(VALUE self) { return SIZET2NUM(table->num_entries); }

    /* What Fiddle calls. */
    static long half(long n) {
      if (n % 2) rb_raise(rb_eArgError, "%ld is odd", n);
      return n / 2;
    }
    static VALUE w_half(VALUE self) { return SIZET2NUM((size_t)half); }

    void Init_words(void) {
      VALUE m = rb_define_module("Words");
      rb_define_const(m, "LOCK", rb_mutex_new());
      rb_define_singleton_method(m, "ensure", w_ensure, 1);
      rb_define_singleton_method(m, "protect", w_protect, 1);
      rb_define_singleton_method(m, "body", w_body, 1);
      rb_define_singleton_method(m, "rescue", w_rescue, 1);
      rb_define_singleton_method(m, "mutex", w_mutex, 1);
      rb_define_singleton_method(m, "without_gvl", w_without, 1);
      rb_define_singleton_method(m, "with_gvl", w_with, 1);
      rb_define_singleton_method(m, "held_gvl", w_held, 1);
      rb_define_singleton_method(m, "left", w_left, 0);
      rb_define_singleton_method(m, "again", w_again, 0);
      rb_define_singleton_method(m, "errinfo", w_errinfo, 0);
      rb_define_singleton_method(m, "clear", w_clear, 0);
      rb_define_singleton_method(m, "ensured", w_ensured, 0);
      table = st_init_table(&picky);
      rb_define_singleton_method(m, "store", w_store, 1);
      rb_define_singleton_method(m, "stored", w_stored, 0);
      rb_define_singleton_method(m, "half", w_half, 0);
    }
  C

  # Undef's word is one of the first; an object's address is a multiple of
  # 8, as the last three are.
  WORDS = <<~RUBY
    require "words"
    def differ = [*0..64, 1000, 1 << 20, 1 << 46].reject { |n| yield(n) == n }
    def all = %i[ensure protect body rescue mutex without_gvl with_gvl held_gvl].map { |name| differ { |n| Words.public_send(name, n) } }
    p all
    other = Thread.new { Thread.stop }
    Thread.pass until other.stop?
    p all
    p Words::LOCK.locked?
  RUBY

  # `$!` and the next error's cause are the error that C left, until a
  # rescue takes an error or C clears it.
  LEFT = <<~'RUBY'
    require "words"
    p Words.left, $!, Words.errinfo
    begin
      raise "next"
    rescue => e
      p e.cause, $!, Words.errinfo
    end
    p $!, Words.errinfo
    Words.left
    Words.clear
    p $!
    %i[again ensured].each do |name|
      Words.left
      Words.public_send(name)
    rescue ArgumentError => e
      p [name, e, e.cause, $!]
    end
    p $!
    at_exit { p [:exit, $!] }
    at_exit { Words.left; p $! }
  RUBY

  TABLE = <<~RUBY
    require "words"
    def store(key)
      Words.store(key)
    rescue ArgumentError => e
      e.message
    end
    p [1, 2, 7, 9, 1, 3].map { |key| store(key) }, Words.stored, $!
  RUBY

  FFI = <<~RUBY
    require "words"
    require "fiddle"
    half = Fiddle::Function.new(Words.half, [Fiddle::TYPE_LONG], Fiddle::TYPE_LONG, need_gvl: true)
    p half.call(8)
    begin
      half.call(7)
    rescue ArgumentError => e
      p e.message
    end
    p $!, half.call(6)
  RUBY

  def setup
    skip Zr::Test::CExt::UNSUPPORTED unless Zr::Test::CExt.supported?
    @ext = Zr::Test::CExt.build("words", SOURCE)
  end

  def test_the_result_of_a_c_function_is_any_word
    assert_as_ruby(WORDS, [{}, { "ZR_THREADS" => "green" }, { "ZR_GC_STRESS" => "1" }])
  end

  def test_the_error_that_rb_protect_caught_stays_until_a_rescue
    assert_as_ruby(LEFT, [{}])
  end

  def test_a_raise_out_of_a_table_s_functions_leaves_the_table
    assert_as_ruby(TABLE, [{}])
  end

  # With the ffi gem's own C, and with zr's port of it.
  def test_a_c_function_that_raises_raises_from_the_ffi_call
    assert_as_ruby(FFI, [{}])
    assert_as_ruby(FFI, [{}], env: { "ZR_NATIVE_EXT" => "-ffi" })
  end

  private

  def assert_as_ruby(program, envs, **options)
    ruby, runs = Zr::Test::CExt.outputs_under(@ext, program, envs, **options)
    assert_equal 0, ruby.status, "ruby failed:\n#{ruby.stderr}"
    runs.zip(envs) do |zr, env|
      assert_equal [ruby.stdout, ruby.status], [zr.stdout, zr.status], "#{env}: #{zr.stderr[0, 1000]}"
    end
  end
end
