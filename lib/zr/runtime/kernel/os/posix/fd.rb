module Zr::Kern
  # Opens the standard descriptors that are closed when the process
  # starts, as ruby's fill_standard_fds does. So a read of stdin gives the
  # end of the file, a write to stdout or stderr fails with EPIPE, and no
  # file that the program opens gets the number of a standard stream.
  #: () -> void
  def zr_os_fill_standard_fds
    zr_os_fill_fd(0, 0)
    zr_os_fill_fd(1, 4)
    zr_os_fill_fd(2, 4)
  end

  # If `fd` is closed, opens one end of a pipe on it and closes the other
  # end. `side` is where pipe(2) stores the end: 0 reads and 4 writes.
  #: (word, word) -> void
  def zr_os_fill_fd(fd, side)
    ends = Machine.slot(8)
    if zr_os_fcntl(Machine.i32(fd), Machine.i32(F_GETFL), 0) < Machine.i32(0) && Libc.pipe(ends) == Machine.i32(0)
      Libc.close(Machine.load32(ends + 4 - side, 0))
      kept = Machine.load32(ends + side, 0)
      if kept != Machine.i32(fd)
        zr_os_fd_move(kept, Machine.i32(fd))
      end
    end
  end

  # Moves the open file of `from` onto the descriptor `to`, and frees
  # `from`: dup2(2), then close(2) of `from`. Returns -1 with errno set
  # when the dup2 fails, and leaves `from` open then.
  #: (i32, i32) -> i32
  def zr_os_fd_move(from, to)
    r = Libc.dup2(from, to)
    if r < Machine.i32(0)
      return r
    end
    Libc.close(from)
    Machine.i32(0)
  end

  # A directory stream that reads the directory open on `fd` and leaves
  # `fd` open: closedir closes the descriptor that it reads, so the stream
  # reads a dup. 0, with errno set, when either call fails.
  #: (i32) -> ptr
  def zr_os_dir_of_fd(fd)
    copy = Libc.dup(fd)
    if copy < Machine.i32(0)
      return Machine.ptr(0)
    end
    d = Libc.fdopendir(copy)
    if d == 0
      e = zr_errno()
      Libc.close(copy)
      zr_os_set_errno(e)
    end
    d
  end

  # Ends a stream of zr_os_dir_of_fd.
  #: (ptr) -> void
  def zr_os_dir_of_fd_close(d)
    Libc.closedir(d)
  end
end
