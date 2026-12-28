# frozen_string_literal: true
# zr-test: runtime

require "test_helper"
require_relative "../support/c_ext"

# C that runs without the GVL (rb_thread_call_without_gvl): on the
# thread's own OS thread, or on a worker OS thread with green threads
# (ZR_THREADS=green), while the program's other threads run; its unblocking
# function stops it for Thread#kill and Thread#raise; and it calls back
# into Ruby with rb_thread_call_with_gvl. Each program gives ruby's
# output, also under ZR_GC_STRESS.
class CExtThreadTest < Minitest::Test
  SOURCE = <<~C
    #include <ruby.h>
    #include <ruby/thread.h>
    #include <stdint.h>
    #include <unistd.h>

    static void *nap(void *ms) { usleep((useconds_t)(intptr_t)ms * 1000); return (void *)42; }
    static VALUE sleep_without_gvl(VALUE self, VALUE ms) {
      void *r = rb_thread_call_without_gvl(nap, (void *)(intptr_t)NUM2INT(ms), RUBY_UBF_IO, NULL);
      return INT2FIX((intptr_t)r);
    }

    static volatile int stop_flag;
    static void *spin(void *arg) { while (!stop_flag) usleep(1000); return (void *)7; }
    static void unblock(void *arg) { stop_flag = 1; }
    static VALUE wait_for_unblock(VALUE self) {
      stop_flag = 0;
      return INT2FIX((intptr_t)rb_thread_call_without_gvl(spin, NULL, unblock, NULL));
    }

    /* A handshake with no clock in it: the C waits, without the GVL, for a
       flag that only another Ruby thread sets, for 30 s at most. */
    static volatile int waiting, flag;
    static void *wait_flag(void *arg) {
      waiting = 1;
      for (int i = 0; i < 30000 && !flag; i++) usleep(1000);
      waiting = 0;
      return (void *)(intptr_t)flag;
    }
    static VALUE wait_for_flag(VALUE self) {
      flag = 0;
      return rb_thread_call_without_gvl(wait_flag, NULL, RUBY_UBF_IO, NULL) ? Qtrue : Qfalse;
    }
    static VALUE is_waiting(VALUE self) { return waiting ? Qtrue : Qfalse; }
    static VALUE set_flag(VALUE self) { flag = 1; return Qnil; }

    static void *in_gvl(void *blk) { return (void *)rb_funcall((VALUE)blk, rb_intern("call"), 0); }
    static void *reenter(void *blk) { usleep(20000); return rb_thread_call_with_gvl(in_gvl, blk); }
    static VALUE call_back(VALUE self, VALUE blk) {
      return (VALUE)rb_thread_call_without_gvl(reenter, (void *)blk, RUBY_UBF_IO, NULL);
    }

    int ruby_thread_has_gvl_p(void);
    static void *ask(void *arg) { return (void *)(intptr_t)(ruby_native_thread_p() * 2 + ruby_thread_has_gvl_p()); }
    static VALUE asked_inside(VALUE self) { return INT2FIX((intptr_t)rb_thread_call_without_gvl(ask, NULL, RUBY_UBF_IO, NULL)); }
    static VALUE asked_outside(VALUE self) { return INT2FIX((intptr_t)ask(NULL)); }

    void Init_nap(void) {
      VALUE m = rb_define_module("Nap");
      rb_define_module_function(m, "sleep", sleep_without_gvl, 1);
      rb_define_module_function(m, "wait_for_unblock", wait_for_unblock, 0);
      rb_define_module_function(m, "wait_for_flag", wait_for_flag, 0);
      rb_define_module_function(m, "waiting?", is_waiting, 0);
      rb_define_module_function(m, "set_flag", set_flag, 0);
      rb_define_module_function(m, "call_back", call_back, 1);
      rb_define_module_function(m, "asked_inside", asked_inside, 0);
      rb_define_module_function(m, "asked_outside", asked_outside, 0);
    }
  C

  RUNS = [{}, { "ZR_GC_STRESS" => "1" }, { "ZR_THREADS" => "green" }, { "ZR_THREADS" => "green", "ZR_GC_STRESS" => "1" }].freeze

  def setup
    skip Zr::Test::CExt::UNSUPPORTED unless Zr::Test::CExt.supported?
    @ext = Zr::Test::CExt.build("nap", SOURCE)
  end

  def assert_same_as_ruby(program)
    ruby, runs = Zr::Test::CExt.outputs_under(@ext, program, RUNS)
    RUNS.zip(runs).each do |env, zr|
      assert_equal [ruby.stdout, ruby.status], [zr.stdout, zr.status], "zr's output differs from ruby's under #{env}\nzr stderr:\n#{zr.stderr}"
    end
  end

  def test_c_without_the_gvl_returns_its_result_alone_and_among_threads
    assert_same_as_ruby(<<~RUBY)
      require "nap"
      p Nap.sleep(5)
      # The thread runs only while the C holds no GVL, and the C returns
      # true only once the thread has run: no tick count, no clock.
      t = Thread.new { Thread.pass until Nap.waiting?; Nap.set_flag }
      p Nap.wait_for_flag
      t.join
      p 3.times.map { Thread.new { Nap.sleep(50) } }.map(&:value)
    RUBY
  end

  def test_an_interrupt_stops_the_c_through_its_unblocking_function
    assert_same_as_ruby(<<~RUBY)
      require "nap"
      t = Thread.new { Nap.wait_for_unblock }
      sleep 0.1
      t.kill
      t.join
      p t.status
      t = Thread.new { Nap.wait_for_unblock }
      sleep 0.1
      t.raise(RuntimeError, "stop")
      begin
        t.join
      rescue RuntimeError => e
        p [e.class, e.message]
      end
      p Thread.new { Nap.sleep(10) }.value
    RUBY
  end

  def test_the_c_calls_back_into_ruby_with_the_gvl
    assert_same_as_ruby(<<~RUBY)
      require "nap"
      p Nap.call_back(-> { [1, 2].sum + 39 })
      other = Thread.new { sleep 0.3 }
      p Nap.call_back(-> { "back in ruby: \#{Thread.current == Thread.main}" })
      p Nap.asked_inside, Nap.asked_outside
      other.join
    RUBY
  end

  # An exception or a throw of rb_thread_call_with_gvl's function leaves
  # the C that runs without the GVL, and the thread goes on with the GVL.
  def test_an_unwind_out_of_the_callback_leaves_the_c
    ruby, runs = Zr::Test::CExt.outputs_under(@ext, <<~RUBY, [{}, { "ZR_GC_STRESS" => "1" }, { "ZR_GVL_CHECK" => "1" }])
      require "nap"
      other = Thread.new { 5.times { Nap.sleep(10) } }
      p catch(:out) { Nap.call_back(-> { throw :out, 1 }) }
      begin
        Nap.call_back(-> { raise "out of the C" })
      rescue RuntimeError => e
        p e.message
      end
      p Nap.call_back(-> { catch(:out) { Nap.call_back(-> { throw :out, 2 }) } })
      other.join
      p Nap.sleep(1)
    RUBY
    runs.each { |zr| assert_equal [ruby.stdout, ruby.status], [zr.stdout, zr.status], zr.stderr.to_s[0, 2000] }
  end

  # What the ffi gem's C does: it keeps a struct of each thread under a
  # thread-local key, whose destructor frees it as the OS thread ends,
  # after the thread gave the GVL away.
  ENDS = <<~C
    #include <ruby.h>
    #include <ruby/thread.h>
    #include <ruby/thread_native.h>
    #include <pthread.h>
    #include <stdint.h>
    #include <unistd.h>

    static pthread_key_t key;
    static rb_nativethread_lock_t lock;
    static void drop(void *p) { xfree(p); }
    static void *nap(void *us) {
      rb_nativethread_lock_lock(&lock);
      errno = 0;
      rb_nativethread_lock_unlock(&lock);
      usleep((useconds_t)(intptr_t)us);
      return NULL;
    }
    static VALUE nap_and_keep(VALUE self, VALUE us) {
      if (!pthread_getspecific(key)) pthread_setspecific(key, xcalloc(1, 64));
      VALUE held = rb_ary_new_from_args(1, rb_str_new_cstr("held by C alone"));
      rb_thread_call_without_gvl(nap, (void *)(intptr_t)NUM2INT(us), RUBY_UBF_IO, NULL);
      return held;
    }

    int ruby_thread_has_gvl_p(void);
    static void *ask(void *out) {
      int *asked = out;
      asked[0] = ruby_native_thread_p();
      asked[1] = ruby_thread_has_gvl_p();
      return NULL;
    }
    static VALUE asked_on_a_c_thread(VALUE self) {
      pthread_t t;
      int asked[2] = {-1, -1};
      pthread_create(&t, NULL, ask, asked);
      pthread_join(t, NULL);
      return rb_ary_new_from_args(2, INT2FIX(asked[0]), INT2FIX(asked[1]));
    }

    static void *reach(void *out) { return rb_thread_call_with_gvl(ask, out); }
    static VALUE reach_from_a_c_thread(VALUE self) {
      pthread_t t;
      int asked[2];
      pthread_create(&t, NULL, reach, asked);
      pthread_join(t, NULL);
      return Qnil;
    }

    void Init_ends(void) {
      pthread_key_create(&key, drop);
      rb_nativethread_lock_initialize(&lock);
      VALUE m = rb_define_module("Ends");
      rb_define_module_function(m, "nap", nap_and_keep, 1);
      rb_define_module_function(m, "asked", asked_on_a_c_thread, 0);
      rb_define_module_function(m, "reach", reach_from_a_c_thread, 0);
    }
  C

  def test_a_thread_that_ended_frees_what_c_kept_for_it
    @ext = Zr::Test::CExt.build("ends", ENDS)
    ruby, runs = Zr::Test::CExt.outputs_under(@ext, <<~RUBY, [{}, { "ZR_GVL_CHECK" => "1" }, { "ZR_GVL_STRESS" => "1" }, { "ZR_THREADS" => "green" }])
      require "ends"
      p Ends.asked
      20.times do
        ended = 0
        16.times { |i| Thread.new { Ends.nap(50 + (i * 37 % 400)) == ["held by C alone"] or abort("lost"); GC.start; ended += 1 } }
        Ends.nap(1_000) until ended == 16
      end
      p Ends.asked, :ok
    RUBY
    runs.each { |zr| assert_equal [ruby.stdout, ruby.status], [zr.stdout, zr.status], zr.stderr.to_s[0, 2000] }
  end

  # Ruby gives the GVL only to its own threads: one that C started, and
  # that asks for it, ends the process with a message and no at_exit block.
  def test_a_thread_that_c_started_cannot_take_the_gvl
    @ext = Zr::Test::CExt.build("ends", ENDS)
    ruby, runs = Zr::Test::CExt.outputs_under(@ext, <<~RUBY, [{}, { "ZR_THREADS" => "green" }])
      require "ends"
      $stdout.sync = true
      at_exit { puts "at_exit" }
      puts "before"
      Ends.reach
      puts "after"
    RUBY
    assert_equal ["before\n", 1], [ruby.stdout, ruby.status], ruby.stderr
    runs.each { |zr| assert_equal ruby, zr }
  end
end
