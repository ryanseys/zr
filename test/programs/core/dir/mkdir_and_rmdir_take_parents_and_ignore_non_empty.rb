# Dir.mkdir(parents:) makes each missing directory of the path, and
# Dir.rmdir(parents:, ignore_non_empty:) removes the empty ones above.
require "tmpdir"
def try = (p yield) rescue puts("#{$!.class}: #{$!.message}")
Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    try { Dir.mkdir("a/b/c") }
    try { Dir.mkdir("a/b/c", parents: true) }
    try { Dir.mkdir("a/b/c", parents: true) }
    try { Dir.mkdir("a//x///y//", parents: true) }
    File.write("f", "")
    try { Dir.mkdir("f/g", parents: true) }
    try { Dir.mkdir("f", parents: true) }
    try { Dir.mkdir("", parents: true) }
    try { Dir.mkdir("n\0l", parents: true) }
    try { Dir.mkdir("p", parents: nil) }
    try { Dir.exist?("a/x/y") }
    try { Dir.rmdir("a") }
    try { Dir.rmdir("a", ignore_non_empty: true) }
    try { Dir.rmdir("a/b/c", parents: true) }
    try { Dir.children("a") }
    try { Dir.rmdir("a/x/y", parents: true) }
    try { Dir.exist?("a") }
    try { Dir.mkdir("k/l/m", parents: true) }
    File.write("k/z", "")
    try { Dir.rmdir("k/l/m", parents: true, ignore_non_empty: :parents) }
    try { Dir.children("k") }
    try { Dir.rmdir("k", ignore_non_empty: :foo) }
    try { Dir.rmdir("nope", ignore_non_empty: true) }
  end
end
