import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

abstract class GreetdResponse {
  final Map<String, Object?> raw;

  const GreetdResponse(this.raw);
}

class GreetdSuccess extends GreetdResponse {
  const GreetdSuccess(super.raw);
}

class GreetdAuthMessage extends GreetdResponse {
  final String type;
  final String message;

  const GreetdAuthMessage(
    super.raw, {
    required this.type,
    required this.message,
  });

  bool get isSecret => type == 'secret';

  bool get isVisible => type == 'visible';

  bool get isInfo => type == 'info';

  bool get isError => type == 'error';

  bool get expectsResponse => isSecret || isVisible;
}

class GreetdErrorResponse extends GreetdResponse {
  final String errorType;
  final String description;

  const GreetdErrorResponse(
    super.raw, {
    required this.errorType,
    required this.description,
  });

  bool get isAuthError => errorType == 'auth_error';
}

class GreetdUnknownResponse extends GreetdResponse {
  const GreetdUnknownResponse(super.raw);
}

class GreetdClient {
  GreetdClient({String? socketPath})
      : socketPath = socketPath ?? Platform.environment['GREETD_SOCK'] ?? '';

  final String socketPath;
  final StreamController<GreetdResponse> _responsesController =
      StreamController<GreetdResponse>.broadcast();
  final List<Completer<GreetdResponse>> _pending = [];
  final List<int> _buffer = [];

  Socket? _socket;
  StreamSubscription<Uint8List>? _subscription;
  bool _started = false;
  Object? _lastError;

  bool get isAvailable {
    if (socketPath.isEmpty) return false;
    return File(socketPath).existsSync();
  }

  bool get isConnected => _socket != null;

  Object? get lastError => _lastError;

  Stream<GreetdResponse> get onResponse => _responsesController.stream;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    if (!isAvailable) return;
    await _connect();
  }

  Future<void> _connect() async {
    try {
      final socket = await Socket.connect(
        InternetAddress(socketPath, type: InternetAddressType.unix),
        0,
      );
      _socket = socket;
      _lastError = null;
      _subscription = socket.listen(
        _handleData,
        onError: _handleError,
        onDone: _handleDone,
        cancelOnError: false,
      );
    } on Exception catch (error) {
      _lastError = error;
      _socket = null;
    }
  }

  void _handleData(Uint8List data) {
    _buffer.addAll(data);
    while (_buffer.length >= 4) {
      final header = Uint8List.fromList(_buffer.sublist(0, 4));
      final length = ByteData.sublistView(header).getUint32(0, Endian.host);
      if (_buffer.length < 4 + length) return;
      final payload = _buffer.sublist(4, 4 + length);
      _buffer.removeRange(0, 4 + length);
      try {
        final text = utf8.decode(payload);
        final decoded = jsonDecode(text);
        if (decoded is! Map) {
          _failPending(GreetdException('Invalid greetd response'));
          continue;
        }
        final response = _parseResponse(
          decoded.map((key, value) => MapEntry('$key', value)),
        );
        if (_pending.isNotEmpty) {
          _pending.removeAt(0).complete(response);
        }
        if (!_responsesController.isClosed) _responsesController.add(response);
      } on FormatException catch (error) {
        _failPending(GreetdException('Invalid greetd response: $error'));
      }
    }
  }

  void _handleError(Object error, StackTrace stackTrace) {
    _lastError = error;
    _failPending(GreetdException('greetd socket error: $error'));
  }

  void _handleDone() {
    _socket = null;
    _failPending(GreetdException('greetd socket closed'));
  }

  void _failPending(GreetdException error) {
    while (_pending.isNotEmpty) {
      _pending.removeAt(0).completeError(error);
    }
  }

  GreetdResponse _parseResponse(Map<String, Object?> json) {
    final type = json['type'] as String? ?? '';
    if (type == 'success') return GreetdSuccess(json);
    if (type == 'auth_message') {
      return GreetdAuthMessage(
        json,
        type: (json['auth_message_type'] ?? json['message_type']) as String? ??
            '',
        message: (json['auth_message'] ?? json['message']) as String? ?? '',
      );
    }
    if (type == 'error') {
      return GreetdErrorResponse(
        json,
        errorType: json['error_type'] as String? ?? 'error',
        description: json['description'] as String? ?? '',
      );
    }
    return GreetdUnknownResponse(json);
  }

  Future<GreetdResponse> _request(Map<String, Object?> request) async {
    if (_socket == null) {
      if (!_started) await start();
      if (_socket == null && isAvailable) await _connect();
    }
    final socket = _socket;
    if (socket == null) {
      throw GreetdException(
        'greetd is not available at "$socketPath"',
      );
    }
    final completer = Completer<GreetdResponse>();
    _pending.add(completer);
    final payload = utf8.encode(jsonEncode(request));
    final header = ByteData(4)..setUint32(0, payload.length, Endian.host);
    socket.add(header.buffer.asUint8List());
    socket.add(payload);
    await socket.flush();
    return completer.future;
  }

  Future<GreetdResponse> createSession(String username) => _request({
        'type': 'create_session',
        'username': username,
      });

  Future<GreetdResponse> postAuthMessageResponse([String? response]) =>
      _request({
        'type': 'post_auth_message_response',
        if (response != null) 'response': response,
      });

  Future<GreetdResponse> startSession(
    List<String> command, {
    Map<String, String> environment = const {},
  }) =>
      _request({
        'type': 'start_session',
        'cmd': command,
        'env': [
          for (final entry in environment.entries)
            '${entry.key}=${entry.value}',
        ],
      });

  Future<GreetdResponse> cancelSession() => _request({
        'type': 'cancel_session',
      });

  Future<void> stop() async {
    _started = false;
    await _subscription?.cancel();
    _subscription = null;
    await _socket?.close();
    _socket = null;
    _buffer.clear();
    _failPending(GreetdException('greetd client stopped'));
  }

  Future<void> dispose() async {
    await stop();
    await _responsesController.close();
  }
}

class GreetdException implements Exception {
  final String message;

  const GreetdException(this.message);

  @override
  String toString() => 'GreetdException: $message';
}
