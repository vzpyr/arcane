import 'dart:ffi';

const int afUnix = 1;
const int sockStream = 1;
const int msgNoSignal = 0x4000;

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

typedef _ReadNative = IntPtr Function(
  Int32 fd,
  Pointer<Uint8> buffer,
  IntPtr count,
);

typedef _ReadDart = int Function(int fd, Pointer<Uint8> buffer, int count);

typedef _SendNative = IntPtr Function(
  Int32 fd,
  Pointer<Uint8> buffer,
  IntPtr count,
  Int32 flags,
);

typedef _SendDart = int Function(
  int fd,
  Pointer<Uint8> buffer,
  int count,
  int flags,
);

typedef _CloseNative = Int32 Function(Int32 fd);

typedef _CloseDart = int Function(int fd);

class LibcBindings {
  LibcBindings._();

  static final DynamicLibrary _library = DynamicLibrary.process();

  static final _SocketPairDart _socketPair =
      _library.lookupFunction<_SocketPairNative, _SocketPairDart>(
    'socketpair',
  );

  static final _ReadDart _read =
      _library.lookupFunction<_ReadNative, _ReadDart>('read');

  static final _SendDart _send =
      _library.lookupFunction<_SendNative, _SendDart>('send');

  static final _CloseDart _close =
      _library.lookupFunction<_CloseNative, _CloseDart>('close');

  static int socketPair(Pointer<Int32> fds) =>
      _socketPair(afUnix, sockStream, 0, fds);

  static int read(int fd, Pointer<Uint8> buffer, int count) =>
      _read(fd, buffer, count);

  static int send(int fd, Pointer<Uint8> buffer, int count, int flags) =>
      _send(fd, buffer, count, flags);

  static int close(int fd) => _close(fd);
}
