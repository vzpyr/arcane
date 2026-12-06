import 'dart:ffi';

const int afUnix = 1;
const int afBluetooth = 31;
const int sockStream = 1;
const int sockSeqpacket = 5;
const int btprotoL2cap = 0;
const int bdaddrBredr = 0;
const int msgNoSignal = 0x4000;

const int fGetFl = 3;
const int fSetFl = 4;
const int oNonBlock = 2048;

const int solSocket = 1;
const int soError = 4;

const int eAgain = 11;
const int eWouldBlock = 11;
const int eIntr = 4;
const int eInProgress = 115;

const int pollIn = 0x0001;
const int pollOut = 0x0004;
const int pollErr = 0x0008;
const int pollHup = 0x0010;
const int pollNval = 0x0020;

final class SockAddrL2 extends Struct {
  @Uint16()
  external int l2Family;

  @Uint16()
  external int l2Psm;

  @Array(6)
  external Array<Uint8> l2Bdaddr;

  @Uint16()
  external int l2Cid;

  @Uint8()
  external int l2BdaddrType;
}

final class PollFd extends Struct {
  @Int32()
  external int fd;

  @Int16()
  external int events;

  @Int16()
  external int revents;
}

typedef _SocketNative = Int32 Function(
  Int32 domain,
  Int32 type,
  Int32 protocol,
);
typedef _SocketDart = int Function(int domain, int type, int protocol);

typedef _SocketPairNative = Int32 Function(
  Int32 domain,
  Int32 type,
  Int32 protocol,
  Pointer<Int32> fds,
);
typedef _SocketPairDart = int Function(
  int domain,
  int type,
  int protocol,
  Pointer<Int32> fds,
);

typedef _ConnectNative = Int32 Function(
  Int32 sockfd,
  Pointer<SockAddrL2> addr,
  Uint32 addrlen,
);
typedef _ConnectDart = int Function(
  int sockfd,
  Pointer<SockAddrL2> addr,
  int addrlen,
);

typedef _PollNative = Int32 Function(
  Pointer<PollFd> fds,
  UnsignedLong nfds,
  Int32 timeout,
);
typedef _PollDart = int Function(
  Pointer<PollFd> fds,
  int nfds,
  int timeout,
);

typedef _FcntlNative = Int32 Function(Int32 fd, Int32 cmd, Int32 arg);
typedef _FcntlDart = int Function(int fd, int cmd, int arg);

typedef _GetsockoptNative = Int32 Function(
  Int32 sockfd,
  Int32 level,
  Int32 optname,
  Pointer<Int32> optval,
  Pointer<Uint32> optlen,
);
typedef _GetsockoptDart = int Function(
  int sockfd,
  int level,
  int optname,
  Pointer<Int32> optval,
  Pointer<Uint32> optlen,
);

typedef _RecvNative = IntPtr Function(
  Int32 sockfd,
  Pointer<Uint8> buf,
  IntPtr len,
  Int32 flags,
);
typedef _RecvDart = int Function(
  int sockfd,
  Pointer<Uint8> buf,
  int len,
  int flags,
);

typedef _SendNative = IntPtr Function(
  Int32 sockfd,
  Pointer<Uint8> buf,
  IntPtr len,
  Int32 flags,
);
typedef _SendDart = int Function(
  int sockfd,
  Pointer<Uint8> buf,
  int len,
  int flags,
);

typedef _CloseNative = Int32 Function(Int32 fd);
typedef _CloseDart = int Function(int fd);

typedef _ErrnoLocationNative = Pointer<Int32> Function();
typedef _ErrnoLocationDart = Pointer<Int32> Function();

class L2capBindings {
  L2capBindings._();

  static final DynamicLibrary _lib = DynamicLibrary.process();

  static final _SocketDart socket =
      _lib.lookupFunction<_SocketNative, _SocketDart>('socket');

  static final _SocketPairDart _socketPair =
      _lib.lookupFunction<_SocketPairNative, _SocketPairDart>('socketpair');

  static final _ConnectDart connect =
      _lib.lookupFunction<_ConnectNative, _ConnectDart>('connect');

  static final _PollDart poll =
      _lib.lookupFunction<_PollNative, _PollDart>('poll');

  static final _FcntlDart fcntl =
      _lib.lookupFunction<_FcntlNative, _FcntlDart>('fcntl');

  static final _GetsockoptDart getsockopt =
      _lib.lookupFunction<_GetsockoptNative, _GetsockoptDart>('getsockopt');

  static final _RecvDart recv =
      _lib.lookupFunction<_RecvNative, _RecvDart>('recv');

  static final _SendDart send =
      _lib.lookupFunction<_SendNative, _SendDart>('send');

  static final _CloseDart close =
      _lib.lookupFunction<_CloseNative, _CloseDart>('close');

  static final _ErrnoLocationDart _errnoLocation =
      _lib.lookupFunction<_ErrnoLocationNative, _ErrnoLocationDart>(
    '__errno_location',
  );

  static int socketPair(Pointer<Int32> fds) =>
      _socketPair(afUnix, sockStream, 0, fds);

  static int get errno => _errnoLocation().value;
}
