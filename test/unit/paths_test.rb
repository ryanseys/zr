# frozen_string_literal: true

require "test_helper"
require_relative "../../lib/zr/paths"

# The compiler's own directory helpers. They are in place of fileutils
# and tmpdir, so a compiled compiler never loads those libraries.
class PathsTest < Minitest::Test
  def test_tmpdir_uses_mktmpdir_name_and_is_removed_after_block
    kept = nil
    Zr::Paths.tmpdir("zr-paths-") do |dir|
      kept = dir
      assert File.directory?(dir)
      assert_equal 0o700, File.stat(dir).mode & 0o777
      assert_match(/\Azr-paths-\d{8}-#{Process.pid}-[0-9a-z]+\z/, File.basename(dir))
      Zr::Paths.mkdir_p(File.join(dir, "a/b/c"))
      File.write(File.join(dir, "a/b/c/file"), "x")
      File.symlink("/", File.join(dir, "a/root"))
    end
    refute_path_exists kept
  end

  def test_a_scratch_directory_is_removed_when_the_block_raises
    kept = nil
    assert_raises(RuntimeError) do
      Zr::Paths.tmpdir("zr-paths-") do |dir|
        kept = dir
        raise "no"
      end
    end
    refute_path_exists kept
  end

  def test_copy_keeps_the_bytes_the_mode_and_the_times
    Zr::Paths.tmpdir("zr-paths-") do |dir|
      from = File.join(dir, "from")
      to = File.join(dir, "to")
      File.binwrite(from, "\x00zr".b)
      File.chmod(0o751, from)
      File.utime(Time.at(1_000_000_000), Time.at(1_000_000_000), from)
      File.write(to, "an older and longer file")

      Zr::Paths.copy(from, to)

      assert_equal "\x00zr".b, File.binread(to)
      assert_equal 0o751, File.stat(to).mode & 0o7777
      assert_equal File.stat(from).mtime, File.stat(to).mtime
    end
  end

  def test_mkdir_p_leaves_a_directory_that_is_there
    Zr::Paths.tmpdir("zr-paths-") do |dir|
      Zr::Paths.mkdir_p(dir)
      Zr::Paths.mkdir_p(File.join(dir, "x"))
      Zr::Paths.mkdir_p(File.join(dir, "x"))
      assert File.directory?(File.join(dir, "x"))
      File.write(File.join(dir, "f"), "")
      assert_raises(Errno::EEXIST) { Zr::Paths.mkdir_p(File.join(dir, "f")) }
    end
  end

  # A build with a path root (`--path-root`) writes a path below zr's root
  # or below its working directory as the path root plus the rest of the path.
  def test_path_root_replaces_gem_and_build_directory_prefixes
    Zr::Paths.tmpdir("zr-paths-") do |dir|
      Dir.chdir(dir) do
        Zr::Paths.root = "/src/"
        here = Dir.pwd
        assert_equal "/src/lib/zr/runtime/core/string.rb", Zr::Paths.shown(File.join(Zr::Paths::ROOT, "lib/zr/runtime/core/string.rb"))
        assert_equal "/src/lib/a.rb", Zr::Paths.shown(File.join(here, "lib/a.rb"))
        assert_equal "/src", Zr::Paths.shown(here)
        assert_equal "/elsewhere/a.rb", Zr::Paths.shown("/elsewhere/a.rb")
        assert_equal "#{here}x/a.rb", Zr::Paths.shown("#{here}x/a.rb")
        assert_equal "a.rb", Zr::Paths.shown("a.rb")
        assert_equal "<internal:gem_prelude>", Zr::Paths.shown("<internal:gem_prelude>")
        Zr::Paths.root = "/"
        assert_equal "/lib/a.rb", Zr::Paths.shown(File.join(here, "lib/a.rb"))
        assert_equal "/", Zr::Paths.shown(here)
      end
    end
  ensure
    Zr::Paths.root = nil
  end

  # With no path root, a file of the install (lib/, vendor/) is written
  # below /zr, so two installs write the same bytes; any other path,
  # also a checkout's tests, is written as it is.
  def test_no_path_root_writes_the_install_s_files_below_zr
    Zr::Paths.root = nil
    root = Zr::Paths::ROOT
    assert_equal "/zr/lib/zr/runtime/core/string.rb", Zr::Paths.shown(File.join(root, "lib/zr/runtime/core/string.rb"))
    assert_equal "/zr/vendor/ruby/lib/ruby/4.1.0/set.rb", Zr::Paths.shown(File.join(root, "vendor/ruby/lib/ruby/4.1.0/set.rb"))
    test = File.join(root, "test/programs/a.rb")
    assert_same test, Zr::Paths.shown(test)
    assert_equal "#{root}/libx/a.rb", Zr::Paths.shown("#{root}/libx/a.rb")
    assert_equal "a.rb", Zr::Paths.shown("a.rb")
  end

  def test_local_is_the_inverse_of_portable
    path = File.join(Zr::Paths::ROOT, "vendor/ruby/lib/ruby/4.1.0/set.rb")
    assert_equal path, Zr::Paths.local(Zr::Paths.portable(path))
    assert_equal "/zr/test/a.rb", Zr::Paths.local("/zr/test/a.rb"), "only the install's own directories map back"
    assert_equal "/elsewhere/a.rb", Zr::Paths.local("/elsewhere/a.rb")
  end

  # The longer of the two directories wins. Thus a gem inside the build
  # directory writes its files below the root, the same as a gem outside it.
  def test_the_longer_directory_is_the_one_a_path_is_written_below
    Dir.chdir(File.dirname(Zr::Paths::ROOT)) do
      Zr::Paths.root = "/src"
      assert_equal "/src/lib/zr/runtime/core/string.rb", Zr::Paths.shown(File.join(Zr::Paths::ROOT, "lib/zr/runtime/core/string.rb"))
    end
  ensure
    Zr::Paths.root = nil
  end

  # A clone is a checkout, except the one that bundler makes for a git
  # source: that is an install.
  def test_a_bundler_git_clone_is_not_a_checkout
    Dir.mktmpdir do |dir|
      clone = File.join(dir, "zr")
      bundled = File.join(dir, "bundle/ruby/#{Zr::RUBY_LIB_VERSION}/bundler/gems/zr-0123abcd")
      [clone, bundled].each { |root| FileUtils.mkdir_p(File.join(root, ".git")) }
      assert Zr::Paths.checkout?(clone)
      refute Zr::Paths.checkout?(bundled)
      refute Zr::Paths.checkout?(dir)
    end
  end
  def test_the_user_cache_needs_home_or_xdg_cache_home
    saved = ENV.to_h.slice("XDG_CACHE_HOME")
    ENV["XDG_CACHE_HOME"] = "/cache"
    assert_equal "/cache/zr", Zr::Paths.user_cache
    ENV.delete("XDG_CACHE_HOME")
    # Dir.home raises when HOME is unset and the user has no passwd entry.
    no_home = ->(*) { raise ArgumentError, "couldn't find login name" }
    error = stub_method(Dir, :home, no_home) { assert_raises(Zr::Paths::Missing) { Zr::Paths.user_cache } }
    assert_match(/\AHOME is not set, .* set ZR_CACHE/, error.message)
  ensure
    ENV.update(saved)
    ENV.delete("XDG_CACHE_HOME") unless saved.key?("XDG_CACHE_HOME")
  end

  # Two zr processes that build one cache file: the second waits, then
  # uses the first one's file.
  def test_once_builds_a_file_one_time
    Dir.mktmpdir do |dir|
      path = File.join(dir, "sub/runtime.o")
      built = 0
      once = Zr::Paths.once(path) do
        built += 1
        File.write(path, "x")
      end
      assert_equal path, once
      Zr::Paths.once(path) { built += 1 }
      assert_equal 1, built

      other = File.join(dir, "eval.o")
      ready, go = IO.pipe
      holder = fork do
        File.open("#{other}.lock", File::RDWR | File::CREAT) do |lock|
          lock.flock(File::LOCK_EX)
          ready.close
          go.write("locked")
          go.close
          sleep 0.3
          File.write(other, "theirs")
        end
      end
      go.close
      ready.read
      waited = false
      Zr::Paths.once(other, waiting: -> { waited = true }) { flunk "built a file that another process built" }
      Process.wait(holder)
      assert waited
      assert_equal "theirs", File.read(other)
    end
  end

  def test_write_atomic_leaves_no_part_file_when_the_write_fails
    Dir.mktmpdir do |dir|
      path = File.join(dir, "file")
      Dir.mkdir(path) # rename onto a directory fails
      assert_raises(SystemCallError) { Zr::Paths.write_atomic(path, "x") }
      assert_equal ["file"], Dir.children(dir)
    end
  end

  # zr loads code from its cache, so the cache must be this user's alone.
  def test_a_new_cache_is_private
    Dir.mktmpdir do |dir|
      cache = File.join(dir, "a/cache")

      assert_equal cache, Zr::Paths.trusted!(cache)
      assert_equal 0o700, File.stat(cache).mode & 0o777
    end
  end

  def test_a_cache_that_others_can_write_is_refused
    Dir.mktmpdir do |dir|
      File.chmod(0o777, dir)
      error = assert_raises(Zr::Paths::Untrusted) { Zr::Paths.trusted!(dir) }

      assert_includes error.message, "other users can write to the cache #{dir} (mode 0777)"
      assert_includes error.message, "chmod go-w #{dir}"
    end
  end

  # /tmp is world-writable with the sticky bit: no other user can rename
  # a directory in it away.
  def test_a_cache_below_a_sticky_directory_is_trusted
    Dir.mktmpdir do |dir|
      shared = File.join(dir, "shared")
      Dir.mkdir(shared)
      File.chmod(0o1777, shared)

      assert Zr::Paths.trusted!(File.join(shared, "cache"))
      File.chmod(0o777, shared)
      assert_raises(Zr::Paths::Untrusted) { Zr::Paths.trusted!(File.join(shared, "cache")) }
    end
  end

  def test_a_cache_of_another_user_is_refused
    Dir.mktmpdir do |dir|
      real = File.method(:stat)
      theirs = Struct.new(:mode, :uid) do
        def owned? = false
      end.new(0o40700, 4242)
      error = stub_method(File, :stat, ->(path) { path == dir ? theirs : real.call(path) }) do
        assert_raises(Zr::Paths::Untrusted) { Zr::Paths.trusted!(dir) }
      end

      assert_includes error.message, "belongs to another user (uid 4242)"
    end
  end

  # zr build writes its output beside it, then renames it in place, under
  # the output's own name.
  def test_publish_renames_the_draft_into_place
    Dir.mktmpdir do |dir|
      out = File.join(dir, "app")
      File.write(out, "old")
      Zr::Paths.publish(out) do |draft|
        assert_equal "app", File.basename(draft)
        refute_equal dir, File.dirname(draft)
        File.write(draft, "new")
      end

      assert_equal "new", File.read(out)
      assert_equal ["app"], Dir.children(dir)
    end
  end

  # A pipe stands for /dev/null: were this to break, a run by root would
  # put a file in the place of the device.
  def test_publish_writes_into_a_pipe_or_a_device
    Dir.mktmpdir do |dir|
      out = File.join(dir, "pipe")
      File.mkfifo(out)
      reader = Thread.new { File.binread(out) }
      Zr::Paths.publish(out) { |draft| File.write(draft, "new") }

      assert_equal ["new", "fifo"], [reader.value, File.ftype(out)]
      assert_equal ["pipe"], Dir.children(dir)
    end
  end

  def test_publish_leaves_the_old_file_when_the_build_stops
    Dir.mktmpdir do |dir|
      out = File.join(dir, "app")
      File.write(out, "old")
      assert_raises(RuntimeError) do
        Zr::Paths.publish(out) do |draft|
          File.write(draft, "half")
          raise "stopped"
        end
      end

      assert_equal "old", File.read(out)
      assert_equal ["app"], Dir.children(dir)
      assert_raises(Errno::EISDIR) { Zr::Paths.publish(dir) { nil } }
    end
  end

  def test_an_executable_mode_follows_the_umask
    was = File.umask(0o027)
    assert_equal 0o750, Zr::Paths.exec_mode
  ensure
    File.umask(was)
  end
end
