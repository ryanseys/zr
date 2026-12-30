# frozen_string_literal: true

source "https://rubygems.org"

# zr has no runtime dependencies (zr.gemspec): a program's library is
# vendor/ruby and lib/zr/runtime/ext. These are the tools to build and test zr. The
# ruby that every expected output comes from is the pinned ruby with the
# gems of its own install, never this bundle (test/support/harness/reference.rb).
gemspec

group :development, :test do
  gem "rake", "~> 13.0"
  # The test framework. `bin/minitest` runs it.
  gem "minitest", "~> 6.0"
  # Obj::JIT's in-process host for the checks. A bundled gem, not a default
  # one, in ruby 4.
  gem "fiddle", "~> 1.1"
  # The clock `zr-dev bench` measures with: `Benchmark.measure` gives a
  # child's user and system time beside the wall clock. A bundled
  # gem too, so it is named here to be required under bundler.
  gem "benchmark", "~> 0.5"
  gem "simplecov", "~> 1.3", require: false
  # The host's collector reads the locals of the kernel's frames on the
  # Ruby stack (`Machine::Host#live_roots`). The host runs only in the
  # tests and in zr-dev; a build never loads it.
  gem "debug_inspector", "~> 1.2"
end

# Not part of a build or a test run.
group :development do
  # bin/console. A bundled gem, so it is named here to be required under
  # bundler.
  gem "irb"
  # The sampling profiler for the compiler's hot paths.
  gem "vernier", "~> 1.0"
  # The objects that a step allocates and keeps, by file and line: most of
  # a cold build's collector time marks them.
  gem "memory_profiler", "~> 1.1", require: false
  # Two forms of one hot method, compared with their variance.
  gem "benchmark-ips", "~> 2.14", require: false
  # `rake lint`: RuboCop's Lint cops and the cops that .rubocop.yml adds.
  gem "rubocop", "~> 1.89", require: false
  # The Performance cops find allocations and calls that the compiler's
  # hot paths do not need.
  gem "rubocop-performance", "~> 1.27", require: false
  # The Minitest cops keep the assertions in one form, with the better
  # failure message.
  gem "rubocop-minitest", "~> 0.40", require: false
  # The thread-safety cops find state that a class or a module shares
  # between threads: the server, the test workers and the host machine
  # run threads.
  gem "rubocop-thread_safety", "~> 0.8", require: false
  # Reads the inline types for `bin/sorbet` (tool/lib/zr/dev/signatures.rb).
  gem "rbs", "~> 4.2", require: false
end
