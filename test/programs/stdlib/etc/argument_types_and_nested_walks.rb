require "etc"
p((Etc.confstr(-1) rescue $!.class), (Etc.sysconf(-1) rescue $!.class))
p((Etc.getgrgid("foo") rescue $!.class), (Etc.getgrgid(nil) rescue $!.class), (Etc.getpwuid(nil) rescue $!.class))
p((Etc.getgrnam(123) rescue $!.class), (Etc.getpwnam(nil) rescue $!.class))
p Etc.getpwuid.name == Etc.getpwuid(Process.uid).name
p((Etc.group { Etc.group { } } rescue $!), (Etc.passwd { Etc.passwd { } } rescue $!))
p Etc.group { break 1 }
bad = Object.new; def bad.to_str = 1
p((Etc.getpwnam(bad) rescue $!), (Etc.getgrnam(bad) rescue $!), (Etc.getpwnam("a\0b") rescue $!))
# zr-test: needs users
