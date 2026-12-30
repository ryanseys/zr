module Zr::Kern
  # The darwin part of the socket calls: the BSD sockaddr with its length
  # byte, the layout of struct addrinfo, and getpeereid.

  # On this platform, a send on a connected datagram socket can fail with
  # EPROTOTYPE for a short time while the socket closes. ruby tries again.
  EPROTOTYPE = 41
  EAI_SYSTEM = 11

  # struct msghdr: the name and its length, the iovecs and their count,
  # the control buffer and its length as 32 bits at 40, and the flags at
  # 44.
  MSGHDR_LEN = 48
  MSGHDR_FLAGS = 44

  # The length of a sockaddr, as rsock_sockaddr_len reads it: its length
  # byte, or else the structure size for its family.
  #: (ptr) -> word
  def zr_os_sockaddr_len(addr)
    n = Machine.u8(Machine.load8(addr, 0))
    if n != 0
      return n
    end
    family = Machine.u8(Machine.load8(addr, 1))
    if family == 2
      return 16
    end
    if family == 30
      return 28
    end
    family == 1 ? 106 : 2
  end

  # One resolver result as [family, socktype, protocol, sockaddr,
  # canonical name or nil]. darwin's addrinfo keeps the address length at
  # 16, the canonical name at 24 and the address at 32.
  #: (ptr) -> value
  def zr_os_addrinfo_row(node)
    row = zr_ary_new(5)
    zr_ary_push(row, zr_fix(Machine.u32(Machine.load32(node, 4))))
    zr_ary_push(row, zr_fix(Machine.u32(Machine.load32(node, 8))))
    zr_ary_push(row, zr_fix(Machine.u32(Machine.load32(node, 12))))
    zr_ary_push(row, zr_sock_bytes(Machine.ptr(Machine.load64(node, 32)), Machine.u32(Machine.load32(node, 16))))
    zr_ary_push(row, zr_sock_cstr(Machine.ptr(Machine.load64(node, 24))))
    row
  end

  #: (ptr) -> ptr
  def zr_os_addrinfo_next(node)
    Machine.ptr(Machine.load64(node, 40))
  end

  # Whether the descriptor is a socket that needs a connection and has
  # none, such as one that listens. It is ready for no read and no write,
  # and both fail at once. A look at the next byte fails in the same way.
  # This platform has no query for a socket that listens.
  MSG_PEEK_NOWAIT = 130
  ENOTCONN = 57

  #: (value) -> value
  def zr_os_unconnected_p(fd)
    n = Libc.recvfrom(zr_sock_fd(fd), Machine.slot(8), 1, Machine.i32(MSG_PEEK_NOWAIT), Machine.ptr(0), Machine.ptr(0))
    zr_bool(n < 0 && zr_errno() == ENOTCONN)
  end

  # The peer's effective user and group.
  #: (value) -> value
  def zr_os_peereid(fd)
    ids = Machine.slot(8)
    if Libc.getpeereid(zr_sock_fd(fd), ids, ids + 4) < Machine.i32(0)
      return zr_fix(0 - zr_errno())
    end
    out = zr_ary_new(2)
    zr_ary_push(out, zr_fix(Machine.u32(Machine.load32(ids, 0))))
    zr_ary_push(out, zr_fix(Machine.u32(Machine.load32(ids, 4))))
    out
  end
end
