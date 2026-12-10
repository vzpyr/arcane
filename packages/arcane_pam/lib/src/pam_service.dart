import 'dart:async';
import 'dart:isolate';

import 'pam_bindings.dart';
import 'pam_models.dart';
import 'pam_session.dart';

class _PamAuthRequest {
  final String serviceName;
  final String username;
  final String password;
  final List<String> responses;
  final Map<PamItemType, String> items;

  const _PamAuthRequest({
    required this.serviceName,
    required this.username,
    required this.password,
    required this.responses,
    this.items = const {},
  });
}

class PamAuthSession {
  PamAuthSession._({
    required Isolate isolate,
    required ReceivePort receivePort,
    required int writeFd,
  })  : _isolate = isolate,
        _receivePort = receivePort,
        _writeFd = writeFd;

  final Isolate _isolate;
  final ReceivePort _receivePort;
  int _writeFd;
  StreamSubscription<Object?>? _subscription;
  final StreamController<PamAuthEvent> _eventsController =
      StreamController<PamAuthEvent>.broadcast();
  final Completer<PamResult> _resultCompleter = Completer<PamResult>();
  final Completer<void> _exitCompleter = Completer<void>();
  Future<void>? _disposeFuture;
  bool _completed = false;
  bool _cancelled = false;
  bool _portClosed = false;

  Stream<PamAuthEvent> get events => _eventsController.stream;

  Future<PamResult> get result => _resultCompleter.future;

  bool get isCompleted => _completed;

  bool get isCancelled => _cancelled;

  static Future<PamAuthSession> start({
    required String username,
    required String serviceName,
    Map<PamItemType, String> items = const {},
    bool changeExpiredAuthTok = true,
    bool passwordChangeOnly = false,
    bool expiredOnly = false,
  }) async {
    final pipe = PamPipe.create();
    final receivePort = ReceivePort();
    final encodedItems = {
      for (final entry in items.entries) entry.key.name: entry.value,
    };
    try {
      final isolate = await Isolate.spawn(
        _pamInteractiveMain,
        [
          receivePort.sendPort,
          pipe.readFd,
          serviceName,
          username,
          encodedItems,
          changeExpiredAuthTok,
          passwordChangeOnly,
          expiredOnly,
        ],
      );
      isolate.addErrorListener(receivePort.sendPort);
      isolate.addOnExitListener(receivePort.sendPort);
      final session = PamAuthSession._(
        isolate: isolate,
        receivePort: receivePort,
        writeFd: pipe.writeFd,
      );
      session._listen();
      return session;
    } catch (_) {
      PamPipe.closeFd(pipe.readFd);
      PamPipe.closeFd(pipe.writeFd);
      receivePort.close();
      rethrow;
    }
  }

  void _listen() {
    _subscription = _receivePort.listen((message) {
      if (message is List) {
        final error = message.isEmpty ? 'PAM isolate error' : '${message[0]}';
        _finish(
          PamResult(
            status: PamStatus.unknown,
            code: -1,
            message: error,
          ),
        );
        return;
      }
      if (message == null) {
        if (!_exitCompleter.isCompleted) {
          _exitCompleter.complete();
        }
        _finish(
          PamResult(
            status: _cancelled ? PamStatus.abort : PamStatus.unknown,
            code: -1,
            message: _cancelled ? 'Authentication cancelled' : 'PAM exited',
          ),
        );
        _closeReceivePort();
        return;
      }
      if (message is! Map) return;
      switch (message['type']) {
        case 'message':
          final styleName = message['style']?.toString() ?? '';
          final text = message['text']?.toString() ?? '';
          if (styleName == PamPromptStyle.error.name) {
            if (!_eventsController.isClosed) {
              _eventsController.add(PamErrorEvent(text));
            }
          } else {
            if (!_eventsController.isClosed) {
              _eventsController.add(PamInfoEvent(text));
            }
          }
          break;
        case 'prompt':
          final styleName = message['style']?.toString() ?? '';
          final text = message['text']?.toString() ?? '';
          if (!_eventsController.isClosed) {
            _eventsController.add(
              PamPromptEvent(
                prompt: text,
                echoOn: styleName == PamPromptStyle.echoOn.name,
              ),
            );
          }
          break;
        case 'result':
          _finish(pamResultFromMap(message['result'] as Map));
          break;
      }
    });
  }

  Future<void> respond(String value) async {
    if (_completed || _cancelled || _writeFd < 0) return;
    PamPipe.writeResponse(_writeFd, value);
  }

  Future<void> cancel() async {
    if (_completed || _cancelled) return;
    _cancelled = true;
    final fd = _writeFd;
    _writeFd = -1;
    if (fd >= 0) {
      PamPipe.writeCancel(fd);
      PamPipe.closeFd(fd);
    }
    _finish(
      const PamResult(
        status: PamStatus.abort,
        code: 26,
        message: 'Authentication cancelled',
      ),
    );
  }

  void _finish(PamResult result) {
    if (_completed) return;
    _completed = true;
    final fd = _writeFd;
    _writeFd = -1;
    PamPipe.closeFd(fd);
    if (!_resultCompleter.isCompleted) {
      _resultCompleter.complete(result);
    }
    if (!_eventsController.isClosed) {
      _eventsController.add(PamCompletedEvent(result));
      unawaited(_eventsController.close());
    }
  }

  void _closeReceivePort() {
    if (_portClosed) return;
    _portClosed = true;
    unawaited(_subscription?.cancel());
    _subscription = null;
    _receivePort.close();
  }

  Future<void> dispose() {
    return _disposeFuture ??= _performDispose();
  }

  Future<void> _performDispose() async {
    await cancel();
    if (!_exitCompleter.isCompleted) {
      await _exitCompleter.future.timeout(
        const Duration(seconds: 2),
        onTimeout: () {},
      );
    }
    if (!_exitCompleter.isCompleted) {
      _isolate.kill(priority: Isolate.immediate);
    }
    _closeReceivePort();
  }
}

class PamService {
  PamService({this.serviceName = 'login'});

  final String serviceName;

  static bool get isAvailable => PamBindings.isAvailable;

  Future<PamResult> authenticate({
    required String username,
    required String password,
    String? serviceName,
    List<String>? responses,
    Map<PamItemType, String> items = const {},
  }) {
    final request = _PamAuthRequest(
      serviceName: serviceName ?? this.serviceName,
      username: username,
      password: password,
      responses: responses ?? const [],
      items: items,
    );
    return Isolate.run(() => _authenticate(request));
  }

  Future<PamAuthSession> startAuthSession({
    required String username,
    String? serviceName,
    Map<PamItemType, String> items = const {},
    bool changeExpiredAuthTok = true,
  }) {
    return PamAuthSession.start(
      username: username,
      serviceName: serviceName ?? this.serviceName,
      items: items,
      changeExpiredAuthTok: changeExpiredAuthTok,
    );
  }

  Future<PamAuthSession> changePassword({
    required String username,
    String? serviceName,
    Map<PamItemType, String> items = const {},
    bool expiredOnly = false,
  }) {
    return PamAuthSession.start(
      username: username,
      serviceName: serviceName ?? this.serviceName,
      items: items,
      passwordChangeOnly: true,
      expiredOnly: expiredOnly,
    );
  }

  Future<PamSession> openSession({
    required String username,
    required String password,
    String? serviceName,
    List<String>? responses,
    Map<PamItemType, String> items = const {},
  }) {
    return PamSession.open(
      username: username,
      password: password,
      serviceName: serviceName ?? this.serviceName,
      responses: responses,
      items: items,
    );
  }
}

PamResult _authenticate(_PamAuthRequest request) {
  final bindings = PamBindings();
  final conversation = PamConversation(
    username: request.username,
    password: request.password,
    responses: request.responses,
  );
  PamHandle? handle;
  var code = 0;
  try {
    handle = bindings.start(
      serviceName: request.serviceName,
      username: request.username,
      conversation: conversation,
    );
    for (final entry in request.items.entries) {
      handle.setStringItem(entry.key, entry.value);
    }
    code = handle.authenticate();
    if (code != 0) {
      return _result(handle, code, conversation);
    }
    code = handle.acctMgmt();
    if (code != 0) {
      return _result(handle, code, conversation);
    }
    return PamResult.success(
      messages: List.unmodifiable(conversation.messages),
      username: handle.getStringItem(PamItemType.user),
    );
  } on PamLibraryException {
    rethrow;
  } on PamException catch (error) {
    return PamResult(
      status: pamStatusFromCode(error.code),
      code: error.code,
      message: error.message,
      messages: List.unmodifiable(conversation.messages),
    );
  } catch (_) {
    return PamResult(
      status: PamStatus.unknown,
      code: -1,
      message: 'PAM authentication failed',
      messages: List.unmodifiable(conversation.messages),
    );
  } finally {
    handle?.end(code);
  }
}

void _pamInteractiveMain(List<Object?> args) {
  final reply = args[0] as SendPort;
  final readFd = args[1] as int;
  final serviceName = args[2] as String;
  final username = args[3] as String;
  final rawItems = (args[4] as Map).cast<String, String>();
  final changeExpiredAuthTok = args[5] as bool;
  final passwordChangeOnly = args[6] as bool;
  final expiredOnly = args[7] as bool;

  final bindings = PamBindings();
  final conversation = PamStreamingConversation(
    replyPort: reply,
    readFd: readFd,
  );
  PamHandle? handle;
  var code = 0;
  try {
    handle = bindings.start(
      serviceName: serviceName,
      username: username,
      conversation: conversation,
    );
    for (final entry in rawItems.entries) {
      final itemType = PamItemType.values.firstWhere(
        (item) => item.name == entry.key,
        orElse: () => PamItemType.tty,
      );
      handle.setStringItem(itemType, entry.value);
    }
    if (passwordChangeOnly) {
      code = handle.chauthtok(
        flags: expiredOnly ? pamChangeExpiredAuthtok : 0,
      );
      final res = code == 0
          ? PamResult.success(
              messages: List.unmodifiable(conversation.messages),
              username: handle.getStringItem(PamItemType.user),
            )
          : _result(handle, code, conversation);
      reply.send({'type': 'result', 'result': pamResultMap(res)});
      return;
    }

    code = handle.authenticate();
    if (code != 0) {
      reply.send({
        'type': 'result',
        'result': pamResultMap(_result(handle, code, conversation)),
      });
      return;
    }

    code = handle.acctMgmt();
    if (code == 12 && changeExpiredAuthTok) {
      code = handle.chauthtok(flags: pamChangeExpiredAuthtok);
    }
    if (code != 0) {
      reply.send({
        'type': 'result',
        'result': pamResultMap(_result(handle, code, conversation)),
      });
      return;
    }

    reply.send({
      'type': 'result',
      'result': pamResultMap(
        PamResult.success(
          messages: List.unmodifiable(conversation.messages),
          username: handle.getStringItem(PamItemType.user),
        ),
      ),
    });
  } on PamLibraryException catch (error) {
    reply.send({
      'type': 'result',
      'result': pamResultMap(
        PamResult(
          status: PamStatus.openError,
          code: -1,
          message: error.message,
          messages: List.unmodifiable(conversation.messages),
        ),
      ),
    });
  } on PamException catch (error) {
    reply.send({
      'type': 'result',
      'result': pamResultMap(
        PamResult(
          status: pamStatusFromCode(error.code),
          code: error.code,
          message: error.message,
          messages: List.unmodifiable(conversation.messages),
        ),
      ),
    });
  } catch (_) {
    reply.send({
      'type': 'result',
      'result': pamResultMap(
        PamResult(
          status: PamStatus.unknown,
          code: -1,
          message: 'PAM authentication failed',
          messages: List.unmodifiable(conversation.messages),
        ),
      ),
    });
  } finally {
    handle?.end(code);
    PamPipe.closeFd(readFd);
  }
}

PamResult _result(
  PamHandle handle,
  int code,
  PamConversationHandler conversation,
) {
  return PamResult(
    status: pamStatusFromCode(code),
    code: code,
    message: handle.message(code),
    messages: List.unmodifiable(conversation.messages),
    username: handle.getStringItem(PamItemType.user),
  );
}
