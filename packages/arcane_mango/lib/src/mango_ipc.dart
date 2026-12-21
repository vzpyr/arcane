import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'mango_exceptions.dart';

class MangoIpc {
  MangoIpc({
    String? socketPath,
    Duration timeout = const Duration(seconds: 5),
  })  : _socketPath = _nonEmpty(
          socketPath ?? Platform.environment['MANGO_INSTANCE_SIGNATURE'],
        ),
        _timeout = timeout;

  final String? _socketPath;
  final Duration _timeout;

  String? _unavailableReason;
  Object? _unavailableCause;
  bool _started = false;
  bool _available = false;
  bool _disposed = false;
  final Set<Socket> _watchSockets = {};

  String? get socketPath => _socketPath;

  bool get isAvailable => _available;

  String? get unavailableReason => _unavailableReason;

  Object? get unavailableCause => _unavailableCause;

  Future<void> start() async {
    _ensureNotDisposed();
    _started = true;
    _unavailableReason = null;
    _unavailableCause = null;
    final path = _socketPath;
    if (path == null) {
      _markUnavailable('MANGO_INSTANCE_SIGNATURE is not set');
      return;
    }
    if (!_socketExists(path)) {
      _markUnavailable('Mango IPC socket is not present at $path');
      return;
    }
    _available = true;
  }

  Future<void> stop() async {
    _ensureNotDisposed();
    _started = false;
    _available = false;
    _closeWatchSockets();
  }

  Future<String> request(String command) async {
    _ensureAvailable();
    Socket? socket;
    try {
      socket = await _connect();
      socket.add(utf8.encode('$command\n'));
      await socket.flush();
      final line = await socket
          .cast<List<int>>()
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .first
          .timeout(_timeout);
      return line;
    } on MangoException {
      rethrow;
    } catch (error) {
      throw MangoIpcException(
        'Mango IPC request failed',
        command: command,
        cause: error,
      );
    } finally {
      socket?.destroy();
    }
  }

  Future<Map<String, dynamic>> requestJson(String command) async {
    final line = await request(command);
    return _decodeObject(line, command);
  }

  Stream<Map<String, dynamic>> watch(String command) {
    _ensureAvailable();
    Socket? socket;
    StreamSubscription<String>? lineSubscription;
    var cancelled = false;
    late final StreamController<Map<String, dynamic>> controller;

    void closeSocket() {
      final active = socket;
      socket = null;
      if (active != null) {
        _watchSockets.remove(active);
        active.destroy();
      }
    }

    controller = StreamController<Map<String, dynamic>>(
      onListen: () async {
        try {
          if (cancelled || _disposed || !_available) {
            if (!controller.isClosed) await controller.close();
            return;
          }
          final connected = await _connect();
          if (cancelled || _disposed || !_available) {
            connected.destroy();
            if (!controller.isClosed) await controller.close();
            return;
          }
          socket = connected;
          _watchSockets.add(connected);
          connected.add(utf8.encode('$command\n'));
          await connected.flush();
          if (cancelled || _disposed || !_available) {
            closeSocket();
            if (!controller.isClosed) await controller.close();
            return;
          }
          lineSubscription = connected
              .cast<List<int>>()
              .transform(const Utf8Decoder(allowMalformed: true))
              .transform(const LineSplitter())
              .listen(
            (line) {
              if (cancelled || controller.isClosed) return;
              if (line.trim().isEmpty) return;
              try {
                controller.add(_decodeObject(line, command));
              } catch (error, stackTrace) {
                controller.addError(error, stackTrace);
              }
            },
            onError: (Object error, StackTrace stackTrace) {
              if (cancelled || controller.isClosed) return;
              controller.addError(
                MangoIpcException(
                  'Mango IPC watch failed',
                  command: command,
                  cause: error,
                ),
                stackTrace,
              );
            },
            onDone: () {
              closeSocket();
              if (!controller.isClosed) {
                unawaited(controller.close());
              }
            },
            cancelOnError: false,
          );
        } on MangoException catch (error, stackTrace) {
          closeSocket();
          if (!cancelled && !controller.isClosed) {
            controller.addError(error, stackTrace);
          }
          if (!controller.isClosed) {
            await controller.close();
          }
        } catch (error, stackTrace) {
          closeSocket();
          if (!cancelled && !controller.isClosed) {
            controller.addError(
              MangoIpcException(
                'Mango IPC watch failed',
                command: command,
                cause: error,
              ),
              stackTrace,
            );
          }
          if (!controller.isClosed) {
            await controller.close();
          }
        }
      },
      onCancel: () async {
        cancelled = true;
        final sub = lineSubscription;
        lineSubscription = null;
        closeSocket();
        await sub?.cancel();
      },
    );

    return controller.stream;
  }

  Future<String?> getKeyboardLayout() async {
    final json = await requestJson('get keyboardlayout');
    return _nonEmpty(json['layout'] as String?);
  }

  Stream<String> watchKeyboardLayout() {
    return watch('watch keyboardlayout').map((json) {
      final layout = json['layout'];
      return layout is String ? layout.trim() : '';
    }).where((layout) => layout.isNotEmpty);
  }

  Future<String> dispatch(
    String function, {
    List<String> arguments = const [],
    int? clientId,
  }) {
    final command = StringBuffer('dispatch $function');
    if (arguments.isNotEmpty) {
      command.write(',${arguments.join(',')}');
    }
    if (clientId != null) {
      command.write(' client,$clientId');
    }
    return request(command.toString());
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _started = false;
    _available = false;
    _closeWatchSockets();
  }

  void _closeWatchSockets() {
    final sockets = _watchSockets.toList(growable: false);
    _watchSockets.clear();
    for (final socket in sockets) {
      socket.destroy();
    }
  }

  Future<Socket> _connect() async {
    final path = _socketPath;
    if (path == null) {
      throw MangoUnavailableException(message: _unavailableReason);
    }
    return Socket.connect(
      InternetAddress(path, type: InternetAddressType.unix),
      0,
      timeout: _timeout,
    );
  }

  Map<String, dynamic> _decodeObject(String line, String command) {
    try {
      final decoded = jsonDecode(line);
      if (decoded is Map<String, dynamic>) return decoded;
      throw MangoIpcException(
        'Mango IPC returned non-object JSON',
        command: command,
      );
    } on MangoException {
      rethrow;
    } catch (error) {
      throw MangoIpcException(
        'Mango IPC returned invalid JSON',
        command: command,
        cause: error,
      );
    }
  }

  void _ensureAvailable() {
    _ensureNotDisposed();
    if (!_started || !_available) {
      throw MangoUnavailableException(message: _unavailableReason);
    }
  }

  void _ensureNotDisposed() {
    if (_disposed) throw StateError('MangoIpc has been disposed');
  }

  void _markUnavailable(String reason, {Object? cause}) {
    _available = false;
    _unavailableReason = reason;
    _unavailableCause = cause;
  }
}

bool _socketExists(String path) {
  final type = FileSystemEntity.typeSync(path);
  return type == FileSystemEntityType.unixDomainSock ||
      type == FileSystemEntityType.file;
}

String? _nonEmpty(String? value) {
  if (value == null || value.isEmpty) return null;
  return value;
}
