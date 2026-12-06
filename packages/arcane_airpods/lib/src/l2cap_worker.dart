import 'dart:async';
import 'dart:collection';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'l2cap_bindings.dart';

void l2capWorkerMain(List<Object?> args) {
  final sendPort = args[0] as SendPort;
  final readFd = args[1] as int;
  final address = args[2] as String;
  final psm = args[3] as int;
  final timeoutMs = args[4] as int;
  _L2capWorker(
    sendPort: sendPort,
    wakeupFd: readFd,
    address: address,
    psm: psm,
    connectTimeoutMs: timeoutMs,
  ).run();
}

class _L2capWorker {
  _L2capWorker({
    required this.sendPort,
    required this.wakeupFd,
    required this.address,
    required this.psm,
    required this.connectTimeoutMs,
  });

  final SendPort sendPort;
  final int wakeupFd;
  final String address;
  final int psm;
  final int connectTimeoutMs;

  static const int _cmdSend = 1;
  static const int _cmdClose = 2;
  static const int _recvBufferBytes = 4096;

  final Queue<Uint8List> _outbound = Queue<Uint8List>();
  int _l2capFd = -1;
  bool _stop = false;

  void run() {
    try {
      final fd = _connectL2cap();
      if (fd < 0) {
        return;
      }
      _l2capFd = fd;
      sendPort.send(['connected']);
      _eventLoop();
    } finally {
      if (_l2capFd >= 0) {
        L2capBindings.close(_l2capFd);
        _l2capFd = -1;
      }
      L2capBindings.close(wakeupFd);
      sendPort.send(['closed']);
    }
  }

  List<int>? _parseMacBytes(String mac) {
    final parts = mac.split(':');
    if (parts.length != 6) return null;
    final bytes = List<int>.filled(6, 0);
    for (var i = 0; i < 6; i++) {
      final value = int.tryParse(parts[i], radix: 16);
      if (value == null) return null;
      bytes[i] = value;
    }
    return bytes;
  }

  int _connectL2cap() {
    final macBytes = _parseMacBytes(address);
    if (macBytes == null) {
      sendPort.send(['error', 'Invalid Bluetooth address: $address']);
      return -1;
    }

    final fd = L2capBindings.socket(afBluetooth, sockSeqpacket, btprotoL2cap);
    if (fd < 0) {
      final err = L2capBindings.errno;
      sendPort.send(['error', 'L2CAP socket failed (errno $err)']);
      return -1;
    }

    final flags = L2capBindings.fcntl(fd, fGetFl, 0);
    if (flags >= 0) {
      L2capBindings.fcntl(fd, fSetFl, flags | oNonBlock);
    }

    final addrPtr = calloc<SockAddrL2>();
    final pollPtr = calloc<PollFd>(2);
    final optVal = calloc<Int32>();
    final optLen = calloc<Uint32>();
    try {
      addrPtr.ref.l2Family = afBluetooth;
      final hostPsm = Endian.host == Endian.little
          ? psm
          : (((psm & 0xFF) << 8) | ((psm >> 8) & 0xFF));
      addrPtr.ref.l2Psm = hostPsm;
      for (var i = 0; i < 6; i++) {
        addrPtr.ref.l2Bdaddr[i] = macBytes[5 - i];
      }
      addrPtr.ref.l2Cid = 0;
      addrPtr.ref.l2BdaddrType = bdaddrBredr;

      final rc = L2capBindings.connect(fd, addrPtr, sizeOf<SockAddrL2>());
      if (rc < 0) {
        final err = L2capBindings.errno;
        if (err != eInProgress && err != eAgain) {
          L2capBindings.close(fd);
          sendPort.send(['error', 'L2CAP connect failed (errno $err)']);
          return -1;
        }
        final deadline =
            DateTime.now().add(Duration(milliseconds: connectTimeoutMs));
        while (!_stop) {
          final remaining = deadline.difference(DateTime.now()).inMilliseconds;
          if (remaining <= 0) {
            L2capBindings.close(fd);
            sendPort.send(['error', 'L2CAP connect timed out']);
            return -1;
          }
          pollPtr[0].fd = fd;
          pollPtr[0].events = pollOut | pollErr | pollHup;
          pollPtr[0].revents = 0;
          pollPtr[1].fd = wakeupFd;
          pollPtr[1].events = pollIn;
          pollPtr[1].revents = 0;

          final ready = L2capBindings.poll(pollPtr, 2, remaining);
          if (ready < 0) {
            final pollErrNo = L2capBindings.errno;
            if (pollErrNo == eIntr) continue;
            L2capBindings.close(fd);
            sendPort.send(['error', 'L2CAP poll failed (errno $pollErrNo)']);
            return -1;
          }
          if (ready == 0) {
            L2capBindings.close(fd);
            sendPort.send(['error', 'L2CAP connect timed out']);
            return -1;
          }
          if ((pollPtr[1].revents & pollIn) != 0) {
            _drainControlCommands();
            if (_stop) {
              L2capBindings.close(fd);
              return -1;
            }
          }
          if ((pollPtr[0].revents & (pollOut | pollErr | pollHup)) != 0) {
            optLen.value = sizeOf<Int32>();
            final gRc = L2capBindings.getsockopt(
              fd,
              solSocket,
              soError,
              optVal,
              optLen,
            );
            final sockErr = gRc < 0 ? L2capBindings.errno : optVal.value;
            if (sockErr != 0) {
              L2capBindings.close(fd);
              sendPort.send(['error', 'L2CAP connect error (errno $sockErr)']);
              return -1;
            }
            if ((pollPtr[0].revents & (pollErr | pollHup)) != 0 &&
                (pollPtr[0].revents & pollOut) == 0) {
              L2capBindings.close(fd);
              sendPort.send(['error', 'L2CAP connect closed']);
              return -1;
            }
            break;
          }
        }
      }
      if (_stop) {
        L2capBindings.close(fd);
        return -1;
      }
      return fd;
    } finally {
      calloc.free(addrPtr);
      calloc.free(pollPtr);
      calloc.free(optVal);
      calloc.free(optLen);
    }
  }

  void _eventLoop() {
    final pollPtr = calloc<PollFd>(2);
    final recvBuf = calloc<Uint8>(_recvBufferBytes);
    try {
      while (!_stop && _l2capFd >= 0) {
        pollPtr[0].fd = _l2capFd;
        pollPtr[0].events =
            pollIn | pollErr | pollHup | (_outbound.isNotEmpty ? pollOut : 0);
        pollPtr[0].revents = 0;
        pollPtr[1].fd = wakeupFd;
        pollPtr[1].events = pollIn | pollErr | pollHup;
        pollPtr[1].revents = 0;

        final ready = L2capBindings.poll(pollPtr, 2, -1);
        if (ready < 0) {
          final err = L2capBindings.errno;
          if (err == eIntr) continue;
          sendPort.send(['error', 'L2CAP poll error (errno $err)']);
          break;
        }

        if ((pollPtr[1].revents & (pollIn | pollErr | pollHup)) != 0) {
          _drainControlCommands();
          if (_stop) break;
        }

        if ((pollPtr[0].revents & pollOut) != 0) {
          if (!_flushOutbound()) break;
        }

        if ((pollPtr[0].revents & pollIn) != 0) {
          if (!_readIncoming(recvBuf)) break;
        }

        if ((pollPtr[0].revents & (pollErr | pollHup | pollNval)) != 0) {
          break;
        }
      }
    } finally {
      calloc.free(pollPtr);
      calloc.free(recvBuf);
    }
  }

  bool _readIncoming(Pointer<Uint8> recvBuf) {
    while (!_stop) {
      final n = L2capBindings.recv(_l2capFd, recvBuf, _recvBufferBytes, 0);
      if (n > 0) {
        final copy = Uint8List.fromList(recvBuf.asTypedList(n));
        sendPort.send(['packet', copy]);
        continue;
      }
      if (n == 0) {
        return false;
      }
      final err = L2capBindings.errno;
      if (err == eAgain || err == eWouldBlock || err == eIntr) {
        return true;
      }
      sendPort.send(['error', 'L2CAP read failed (errno $err)']);
      return false;
    }
    return true;
  }

  bool _flushOutbound() {
    while (_outbound.isNotEmpty && !_stop) {
      final packet = _outbound.first;
      final ptr = calloc<Uint8>(packet.length);
      try {
        ptr.asTypedList(packet.length).setAll(0, packet);
        final sent =
            L2capBindings.send(_l2capFd, ptr, packet.length, msgNoSignal);
        if (sent >= 0) {
          _outbound.removeFirst();
          continue;
        }
        final err = L2capBindings.errno;
        if (err == eAgain || err == eWouldBlock || err == eIntr) {
          return true;
        }
        sendPort.send(['error', 'L2CAP write failed (errno $err)']);
        return false;
      } finally {
        calloc.free(ptr);
      }
    }
    return true;
  }

  void _drainControlCommands() {
    final header = calloc<Uint8>(5);
    try {
      while (!_stop) {
        final cmdByte = L2capBindings.recv(wakeupFd, header, 1, msgNoSignal);
        if (cmdByte <= 0) {
          final err = L2capBindings.errno;
          if (cmdByte < 0 && err == eIntr) {
            continue;
          }
          if (cmdByte < 0 && (err == eAgain || err == eWouldBlock)) {
            return;
          }
          _stop = true;
          return;
        }
        final kind = header[0];
        if (kind == _cmdClose) {
          _stop = true;
          return;
        }
        if (kind == _cmdSend) {
          if (!_readExact(wakeupFd, header + 1, 4)) {
            _stop = true;
            return;
          }
          final len = ByteData.sublistView(
            header.asTypedList(5),
            1,
            5,
          ).getUint32(0, Endian.host);
          if (len == 0 || len > 65536) continue;
          final payload = Uint8List(len);
          final buf = calloc<Uint8>(len);
          try {
            if (!_readExact(wakeupFd, buf, len)) {
              _stop = true;
              return;
            }
            payload.setAll(0, buf.asTypedList(len));
            _outbound.addLast(payload);
            _flushOutbound();
          } finally {
            calloc.free(buf);
          }
        }
      }
    } finally {
      calloc.free(header);
    }
  }

  bool _readExact(int fd, Pointer<Uint8> dst, int count) {
    var offset = 0;
    while (offset < count) {
      final n = L2capBindings.recv(fd, dst + offset, count - offset, 0);
      if (n > 0) {
        offset += n;
        continue;
      }
      if (n == 0) return false;
      final err = L2capBindings.errno;
      if (err == eIntr) continue;
      if (err == eAgain || err == eWouldBlock) {
        final p = calloc<PollFd>();
        try {
          p.ref.fd = fd;
          p.ref.events = pollIn;
          p.ref.revents = 0;
          L2capBindings.poll(p, 1, 1000);
        } finally {
          calloc.free(p);
        }
        continue;
      }
      return false;
    }
    return true;
  }
}

class L2capClient {
  L2capClient({
    required this.address,
    this.psm = 0x1001,
    this.connectTimeout = const Duration(seconds: 8),
  });

  final String address;
  final int psm;
  final Duration connectTimeout;

  final StreamController<Uint8List> _packets =
      StreamController<Uint8List>.broadcast();
  final StreamController<String> _errors = StreamController<String>.broadcast();
  final StreamController<void> _closed = StreamController<void>.broadcast();

  Isolate? _isolate;
  ReceivePort? _receive;
  ReceivePort? _exitPort;
  int? _writeFd;
  Completer<bool>? _connectCompleter;
  Completer<void>? _exitCompleter;
  bool _isConnected = false;
  bool _disposed = false;

  bool get isConnected => _isConnected;
  Stream<Uint8List> get onPacket => _packets.stream;
  Stream<String> get onError => _errors.stream;
  Stream<void> get onClosed => _closed.stream;

  Future<bool> connect() async {
    if (_disposed || _isolate != null) return false;
    final fds = calloc<Int32>(2);
    try {
      if (L2capBindings.socketPair(fds) != 0) {
        return false;
      }
      final readFd = fds[0];
      final writeFd = fds[1];
      final readFlags = L2capBindings.fcntl(readFd, fGetFl, 0);
      if (readFlags >= 0) {
        L2capBindings.fcntl(readFd, fSetFl, readFlags | oNonBlock);
      }
      _writeFd = writeFd;
      _receive = ReceivePort();
      _exitPort = ReceivePort();
      _connectCompleter = Completer<bool>();
      _exitCompleter = Completer<void>();
      _receive!.listen(_onMessage);
      _exitPort!.listen((_) {
        if (_exitCompleter != null && !_exitCompleter!.isCompleted) {
          _exitCompleter!.complete();
        }
      });
      _isolate = await Isolate.spawn(
        l2capWorkerMain,
        [
          _receive!.sendPort,
          readFd,
          address,
          psm,
          connectTimeout.inMilliseconds,
        ],
        onExit: _exitPort!.sendPort,
      );
      return await _connectCompleter!.future;
    } catch (_) {
      await close();
      return false;
    } finally {
      calloc.free(fds);
    }
  }

  void _onMessage(Object? message) {
    if (message is! List || message.isEmpty) return;
    final kind = message[0];
    if (kind == 'connected') {
      _isConnected = true;
      if (_connectCompleter != null && !_connectCompleter!.isCompleted) {
        _connectCompleter!.complete(true);
      }
    } else if (kind == 'packet' && message.length > 1) {
      final bytes = message[1];
      if (bytes is Uint8List && !_packets.isClosed) {
        _packets.add(bytes);
      }
    } else if (kind == 'error' && message.length > 1) {
      final err = message[1]?.toString() ?? 'Unknown L2CAP error';
      if (!_errors.isClosed) {
        _errors.add(err);
      }
      if (_connectCompleter != null && !_connectCompleter!.isCompleted) {
        _connectCompleter!.complete(false);
      }
    } else if (kind == 'closed') {
      _isConnected = false;
      if (_connectCompleter != null && !_connectCompleter!.isCompleted) {
        _connectCompleter!.complete(false);
      }
      if (!_closed.isClosed) {
        _closed.add(null);
      }
    }
  }

  bool sendPacket(Uint8List packet) {
    final fd = _writeFd;
    if (_disposed || fd == null || !_isConnected) return false;
    final total = 5 + packet.length;
    final buf = calloc<Uint8>(total);
    try {
      final view = buf.asTypedList(total);
      view[0] = 1;
      ByteData.sublistView(view, 1, 5).setUint32(0, packet.length, Endian.host);
      view.setRange(5, total, packet);
      var offset = 0;
      while (offset < total) {
        final sent =
            L2capBindings.send(fd, buf + offset, total - offset, msgNoSignal);
        if (sent > 0) {
          offset += sent;
          continue;
        }
        final err = L2capBindings.errno;
        if (err == eIntr) continue;
        return false;
      }
      return true;
    } finally {
      calloc.free(buf);
    }
  }

  Future<void> close() async {
    _isConnected = false;
    final fd = _writeFd;
    _writeFd = null;
    if (fd != null) {
      final cmd = calloc<Uint8>(1);
      try {
        cmd[0] = 2;
        L2capBindings.send(fd, cmd, 1, msgNoSignal);
      } finally {
        calloc.free(cmd);
      }
      L2capBindings.close(fd);
    }
    final exitFuture = _exitCompleter?.future;
    if (exitFuture != null) {
      await exitFuture.timeout(
        const Duration(milliseconds: 250),
        onTimeout: () {},
      );
    }
    _receive?.close();
    _receive = null;
    _exitPort?.close();
    _exitPort = null;
    _isolate?.kill(priority: Isolate.beforeNextEvent);
    _isolate = null;
    _exitCompleter = null;
    if (_connectCompleter != null && !_connectCompleter!.isCompleted) {
      _connectCompleter!.complete(false);
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await close();
    await _packets.close();
    await _errors.close();
    await _closed.close();
  }
}
