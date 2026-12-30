# frozen_string_literal: true

# The lanes of CI (.github/workflows/lane.yml): one for each target in
# Zr::Target::ALL, on a runner of its host. A lane builds or restores its
# runtime, then runs the unit files and the programs of its target. The
# nightly run and a run by hand also run all of its programs, in shards.
# A target that Target::SUPPORT calls experimental does not fail the run,
# unless its lane is tier 1.
#
#   ruby .github/scripts/lanes.rb matrix          the lanes, as JSON
#   ruby .github/scripts/lanes.rb matrix --pull-request  the lanes of a pull request
#   ruby .github/scripts/lanes.rb matrix --pull-request --wasm  and wasm32-wasi's
#   ruby .github/scripts/lanes.rb units TRIPLE    the unit files of a lane
#   ruby .github/scripts/lanes.rb untagged        the unit files of no lane
#
# With --run, `units` and `untagged` run bin/minitest on the files.
#
# A unit file goes to the lanes of the kinds of host that it names
# (`# zr-test: on KIND...`, Zr::Test::Needs::KINDS). A file that builds
# programs (`# zr-test: runtime` or `eval`) and names no kind goes to
# each lane that runs on its target's own host, outside a container: it
# tests the runtime of that target. A file whose answers are the same on
# each target (`# zr-test: eval once`) goes to the lane ONCE alone. Any other file is untagged: one job
# on Linux runs it (ci.yml, `units`).

require "json"
require_relative "../../lib/zr/target"
require_relative "../../test/support/needs"

module Lanes
  ROOT = File.expand_path("../..", __dir__)

  # The runner of each target, and what its lane differs in:
  # - jobs: ZR_JOBS for the runtime build, which sets the workers and
  #   turns off the memory bound. Without it, a build takes the cores up
  #   to 6, and Parallel.afforded keeps the workers inside the free memory
  #   (a macos-26 runner has 7 GB, an x86_64 Linux one 16 GB), and
  #   ZR_TIMING prints the count that it chose. darwin's lane sets 3, its
  #   cores: they peak at 4.4 GB of its 7 GB, with no swap, and take 228 s
  #   where two took 294 s.
  # - verify: "0" builds the runtime with no IR check, which the aarch64
  #   Linux lane makes on the same passes; the bundle is the same.
  # - container: the lane runs in the pinned ruby's Alpine image.
  # - host: the runtime that the lane's tests also build for, as the test
  #   harness builds its host's (test/support/built.rb, `targets`).
  # - workers: MT_CPU, the test workers, 4 without it, as measured on full
  #   runs. A runner runs nothing else, so it needs no core and no memory
  #   kept free, as Zr::Test::Workers keeps on a developer's machine. Four
  #   made the shards of arm64 Linux 1.1 to 1.6 times as fast as two, and
  #   three made macOS's units 1.4 times as fast as two. On x86_64, four gained
  #   little and slowed a musl shard down. wasm32-wasi was slower with
  #   three than with two.
  # - big_workers: the test workers of the first shard, which has the big
  #   programs, `workers` without it. A cold build of one that loads
  #   bundler or rdoc holds about 3 GB. With three workers, darwin's 7 GB
  #   were not enough: the other builds pushed it out of memory, and it did
  #   not end in 15 minutes.
  # - shards: the number of nightly program shards, for about 45 minutes
  #   each.
  # - at_once: the shards that run at one time, all of them without it.
  #   GitHub gives an account five macOS runners, and a nightly run that
  #   takes them all makes a pull request wait. darwin's first shard has
  #   the big programs and takes about 40 minutes, the others 15, so three
  #   at once end no later than all of them.
  # - seconds: ZR_TEST_SECONDS, the bound of one program's build and run,
  #   for a runner or a container that builds slowly. wasmtime compiles a
  #   program's module as it runs it, which took over a minute for the
  #   program that loads typeprof.
  # - test_timeout: ZR_TEST_TIMEOUT, the bound of one test, 900 without it.
  #   A test worker builds a program that loads bundler, rdoc or typeprof
  #   on one thread. wasm32-wasi's took up to 8.5 minutes, and darwin's 6
  #   on one runner and over 10 on another.
  # - build_timeout: the minutes of the runtime build step, under the
  #   job's timeout, so a build that runs long fails, and the next steps
  #   keep its cache and its log. A runner that is lost keeps neither:
  #   darwin's runner was lost after 67 to 74 minutes of a build, where a
  #   cold build takes 10 to 20.
  # - slice: the programs of a push past the cli tier, when they are not
  #   SLICE (or WASM_SLICE).
  # - verified: the programs of a push that run with each hit of the
  #   method cache checked. They include lang/methods, so darwin's slice
  #   leaves it out. A pull request runs those of the cache itself
  #   (VERIFIED_BEFORE_MERGE): the others took 85 s of the longest lane,
  #   and x86_64 Linux's slice has lang/methods.
  # - tier: what the lane's failure stops (docs/how-to/release.md). A
  #   release takes each lane whose tests passed; a tier 1 lane that did
  #   not pass stops it. A tier 2 lane (the default) or a tier 3 one that
  #   did not pass is left out of it.
  RUNNERS = {
    "aarch64-apple-darwin" => { os: "macos-26", verify: "0", timeout: 150, build_timeout: 45, jobs: "3", slice: "core/string", shards: 4, at_once: 3,
                                verified: "compiler/cache,compiler/fusion,lang/methods,lang/singleton,lang/refinements",
                                stage1: true, tier: 1, workers: "3", big_workers: "2" },
    "aarch64-linux-gnu" => { os: "ubuntu-24.04-arm", shards: 4, seconds: "180" },
    "aarch64-linux-musl" => { os: "ubuntu-24.04-arm", container: true, vendor: true, shards: 4, seconds: "180" },
    "x86_64-linux-gnu" => { os: "ubuntu-24.04", shards: 4, seconds: "180", tier: 1, workers: "3" },
    "x86_64-linux-musl" => { os: "ubuntu-24.04", container: true, shards: 4, seconds: "180", workers: "3" },
    "wasm32-wasi" => { os: "ubuntu-24.04-arm", host: "aarch64-linux-gnu", shards: 4, seconds: "180", tier: 3, workers: "2" },
  }.freeze

  # The lanes of a pull request: both native back ends, both linkers and
  # the hosts of most users. The other targets run after the merge and at
  # night, and wasm32-wasi also before the merge when the change can break
  # it (changes.rb, `wasm`).
  PULL_REQUEST = %w[aarch64-apple-darwin x86_64-linux-gnu].freeze

  # The lane of the unit files that need one target only.
  ONCE = "x86_64-linux-gnu"

  # The programs of a push: the cli tier and a slice where a libc, an ISA
  # or a link difference shows. Under wasmtime, the dispatch, Array and
  # Hash tests (1,196). Each module carried the whole runtime, which
  # wasmtime compiled again for each test, and they took 47 minutes; a
  # program module preloads the runtime, compiled once for the tier
  # (test/support/harness/wasmtime.rb), and 191 of them took under 3
  # minutes on 2 workers of a laptop.
  SLICE = "lang/methods,core/string"
  WASM_SLICE = "lang/methods,core/array,core/hash"

  VERIFIED_BEFORE_MERGE = "compiler/cache,compiler/fusion"

  module_function

  # Each lane, for a matrix of lane.yml; with `pull_request`, the lanes of
  # a pull request, and with `wasm` also wasm32-wasi's.
  def matrix(pull_request: false, wasm: false)
    targets = Zr::Target::ALL
    targets = targets.select { |target| PULL_REQUEST.include?(target.triple) || (wasm && target.object_format == :wasm) } if pull_request
    targets.map do |target|
      runner = RUNNERS.fetch(target.triple) { raise "no runner for #{target.triple}: add it to Lanes::RUNNERS" }
      shards = runner.fetch(:shards)
      tier = runner.fetch(:tier, 2)
      { triple: target.triple, os: runner.fetch(:os), experimental: target.support == :experimental && tier != 1,
        container: runner.fetch(:container, false), jobs: runner.fetch(:jobs, ""), workers: runner.fetch(:workers, "4"),
        verify: runner.fetch(:verify, "1"),
        timeout: runner.fetch(:timeout, 90), build_timeout: runner.fetch(:build_timeout, 60), builds: [target.triple, *runner[:host]],
        programs: "cli,#{runner[:slice] || (target.object_format == :wasm ? WASM_SLICE : SLICE)}",
        verified: (pull_request && runner[:verified] ? VERIFIED_BEFORE_MERGE : runner.fetch(:verified, "")), shards: (1..shards).to_a, of: shards,
        at_once: runner.fetch(:at_once, shards), big_workers: runner.fetch(:big_workers) { runner.fetch(:workers, "4") },
        test_seconds: runner.fetch(:seconds, "60"), test_timeout: runner.fetch(:test_timeout, "900"),
        vendor: runner.fetch(:vendor, false), stage1: runner.fetch(:stage1, false),
        glibc: target.libc == :glibc, tier: tier, gem_platform: target.gem_platform }
    end
  end

  def files = Dir[File.join(ROOT, "test/unit/*_test.rb")].sort

  # The unit files of the lane of `target`.
  def units(target)
    on_host = !RUNNERS.fetch(target.triple).fetch(:container, false) && !target.link.nil?
    files.select do |file|
      if Zr::Test::Needs.on(file).empty?
        on_host && Zr::Test::Needs.of(file) != :none && (target.triple == ONCE || !Zr::Test::Needs.once?(file))
      else
        Zr::Test::Needs.on?(file, target)
      end
    end
  end

  # The unit files that name no kind of host and build no program.
  def untagged = files.select { |file| Zr::Test::Needs.on(file).empty? && Zr::Test::Needs.of(file) == :none }

  def relative(paths) = paths.map { |path| path.delete_prefix("#{ROOT}/") }
end

if $PROGRAM_NAME == __FILE__
  run = !ARGV.delete("--run").nil?
  if ARGV.first == "matrix"
    puts JSON.generate(Lanes.matrix(pull_request: ARGV.include?("--pull-request"), wasm: ARGV.include?("--wasm")))
    exit
  end
  files = case ARGV
          in ["units", triple] then Lanes.units(Zr::Target.fetch(triple) || abort("lanes: no target #{triple}"))
          in ["untagged"] then Lanes.untagged
          else abort "usage: ruby .github/scripts/lanes.rb matrix [--pull-request [--wasm]] | units TRIPLE [--run] | untagged [--run]"
          end
  files = Lanes.relative(files)
  abort "lanes: no unit files" if files.empty?
  exec(File.join(Lanes::ROOT, "bin/minitest"), *files, chdir: Lanes::ROOT) if run
  puts files
end
