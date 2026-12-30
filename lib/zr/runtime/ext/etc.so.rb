# frozen_string_literal: true

# The user, group and system tables the C library keeps. Ruby ships this
# as an extension; the rows come from getpwnam and its family.
require "rbconfig"
Object.send(:native_module, :Etc)
require "etc_names"

module Etc
  # The version of the etc gem whose C this file ports.
  VERSION = "1.5.1"

  # The rows' members are the OS's own (etc_names). The two database
  # cursors are spelled on the row class as ruby spells them:
  # `Etc::Passwd.each` walks the same table `Etc.passwd` walks.
  Passwd = Struct.new(*PASSWD_MEMBERS)
  def Passwd.each(&block)
    Ractor.send(:main_only!)
    return to_enum(:each) unless block

    # etc_each_passwd returns the class.
    Etc.passwd(&block)
    self
  end

  if const_defined?(:GROUP_MEMBERS, false)
    Group = Struct.new(*GROUP_MEMBERS)
    def Group.each(&block)
      Ractor.send(:main_only!)
      return to_enum(:each) unless block

      Etc.group(&block)
      self
    end
  end

  # The table readers, as etc.c defines them while RB_EXT_RACTOR_SAFE is
  # false (Bug #21115), raise in any Ractor but main.
  module_function

  def getpwnam(name)
    Ractor.send(:main_only!)
    name = Etc.send(:string_arg, name)
    row = Primitive.zr_pw_name(name)
    raise ArgumentError, "can't find user for #{name}" unless row

    Passwd.new(*row)
  end

  def getpwuid(uid = (given = false; nil))
    Ractor.send(:main_only!)
    uid = Process.uid if given == false
    row = Primitive.zr_pw_uid(Integer.send(:uint_operand, uid))
    raise ArgumentError, "can't find user for #{uid}" unless row

    Passwd.new(*row)
  end

  def getgrnam(name)
    Ractor.send(:main_only!)
    name = Etc.send(:string_arg, name)
    row = Primitive.zr_gr_name(name)
    raise ArgumentError, "can't find group for #{name}" unless row

    Group.new(*row)
  end

  def getgrgid(gid = (given = false; nil))
    Ractor.send(:main_only!)
    gid = Process.gid if given == false
    row = Primitive.zr_gr_gid(Integer.send(:uint_operand, gid))
    raise ArgumentError, "can't find group for #{gid}" unless row

    Group.new(*row)
  end

  def setpwent
    Ractor.send(:main_only!)
    Primitive.zr_pw_rewind
  end

  def endpwent
    Ractor.send(:main_only!)
    Primitive.zr_pw_done
  end

  def setgrent
    Ractor.send(:main_only!)
    Primitive.zr_gr_rewind
  end

  def endgrent
    Ractor.send(:main_only!)
    Primitive.zr_gr_done
  end

  def getpwent
    Ractor.send(:main_only!)
    row = Primitive.zr_pw_next
    row && Passwd.new(*row)
  end

  def getgrent
    Ractor.send(:main_only!)
    row = Primitive.zr_gr_next
    row && Group.new(*row)
  end

  # Without a block the whole table comes back as an array, which is what
  # ruby does too.
  def passwd
    Ractor.send(:main_only!)
    return each_row(:getpwent) { |row| yield row } if block_given?

    getpwent
  end

  def group
    Ractor.send(:main_only!)
    return each_row(:getgrent) { |row| yield row } if block_given?

    getgrent
  end

  def each_passwd(&block) = block ? passwd(&block) : to_enum(:each_passwd)
  def each_group(&block) = block ? group(&block) : to_enum(:each_group)

  def nprocessors = Primitive.zr_nprocessors
  def getlogin
    Ractor.send(:main_only!)
    Primitive.zr_login_name
  end

  def sysconfdir
    Ractor.send(:main_only!)
    RbConfig::CONFIG["sysconfdir"]
  end
  def systmpdir = ENV["TMPDIR"] || "/tmp"

  def uname
    names = Primitive.zr_uname or raise SystemCallError.new("uname", Errno::EINVAL::Errno)
    %i[sysname nodename release version machine].zip(names).to_h
  end

  def confstr(name) = Etc.send(:checked, "confstr", Primitive.zr_confstr(Primitive.zr_int_operand_m(name)))
  def sysconf(name) = Etc.send(:checked, "sysconf", Primitive.zr_sysconf(Primitive.zr_int_operand_m(name)))

  # A walk of the table inside another walk of it raises, as etc.c's
  # passwd_blocking and group_blocking do.
  def each_row(reader)
    Primitive.attr! :hidden
    table = reader == :getpwent ? "passwd" : "group"
    raise RuntimeError, "parallel #{table} iteration" if Etc.instance_variable_get(:"@#{table}_walking")

    begin
      Etc.instance_variable_set(:"@#{table}_walking", true)
      __send__(reader == :getpwent ? :setpwent : :setgrent)
      while (row = __send__(reader))
        yield row
      end
      nil
    ensure
      __send__(reader == :getpwent ? :endpwent : :endgrent)
      Etc.instance_variable_set(:"@#{table}_walking", false)
    end
  end

  # StringValueCStr: a String, or what `to_str` makes one, with no NUL.
  def string_arg(name)
    Primitive.attr! :hidden
    name = Primitive.zr_str_operand(name)
    raise ArgumentError, "string contains null byte" if name.b.include?("\0")

    name
  end

  # A negative Integer is the errno of a failed call.
  def checked(call, got)
    Primitive.attr! :hidden
    raise SystemCallError.new(call, -got) if got.is_a?(Integer) && got.negative?

    got
  end
  private :each_row, :string_arg, :checked
  private_class_method :each_row, :string_arg, :checked
end

class IO
  # etc's io_pathconf: fpathconf(3) on the stream's descriptor, and nil
  # for a limit that the system does not have.
  def pathconf(name)
    got = Primitive.zr_io_fpathconf(fileno, IO.send(:c_int, name))
    raise SystemCallError.new("fpathconf", -got) if got.is_a?(Integer) && got.negative?

    got
  end
end
