# In a set of File.fnmatch and Dir.glob, a `]` that comes first stands
# for itself.
require "tmpdir"
p File.fnmatch("[]a]", "]"), File.fnmatch("[]a]", "a"), File.fnmatch("[]a]", "b")
p File.fnmatch("[^]a]", "b"), File.fnmatch("[!]a]", "]"), File.fnmatch("[]", "]"), File.fnmatch("[]]", "]")
p File.fnmatch("[]-a]", "_"), File.fnmatch("{[]a],b}", "]", File::FNM_EXTGLOB)
Dir.mktmpdir do |dir|
  ["]", "a", "b"].each { |name| File.write(File.join(dir, name), "") }
  p Dir.glob("[]a]", base: dir).sort, Dir.glob("[^]a]", base: dir)
end
