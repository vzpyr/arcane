import 'dart:async';
import 'dart:isolate';

import 'pam_bindings.dart';
import 'pam_models.dart';

class PamSession {
  PamSession._(
    this._isolate,
    this._sendPort,
    this._receivePort,
    this._subscription,
    this._closeCompleter,
    this.result,
  );

  final Isolate _isolate;
  final SendPort _sendPort;
  final ReceivePort _receivePort;
  final StreamSubscription<Object?> _subscription;
  final Completer<PamResult> _closeCompleter;
  final PamResult result;
  bool _closed = false;

  static Future<PamSession> open({
    required String username,
    required String password,
    String serviceName = 'login',
    List<String>? responses,
    Map<PamItemType, String> items = const {},
  }) async {
    final receivePort = ReceivePort();
    final encodedItems = {
      for (final entry in items.entries) entry.key.name: entry.value,
    };
    final isolate = await Isolate.spawn(
      _pamSessionMain,
      [
        receivePort.sendPort,
        serviceName,
        username,
        password,
        responses ?? const <String>[],
        encodedItems,
      ],
    );
    isolate.addErrorListener(receivePort.sendPort);
    isolate.addOnExitListener(receivePort.sendPort);
    final openCompleter = Completer<PamSession>();
    final closeCompleter = Completer<PamResult>();
    late StreamSubscription<Object?> subscription;
    subscription = receivePort.listen((message) {
      if (message is List) {
        if (!openCompleter.isCompleted) {
          final error = message.isEmpty ? 'PAM isolate error' : '${message[0]}';
          openCompleter.completeError(PamException(-1, error));
        }
        return;
      }
      if (message == null) {
        if (!openCompleter.isCompleted) {
          openCompleter.completeError(
            const PamException(-1, 'PAM isolate exited'),
          );
        } else if (!closeCompleter.isCompleted) {
          closeCompleter.complete(
            const PamResult(
              status: PamStatus.unknown,
              code: -1,
              message: 'PAM isolate exited',
            ),
          );
        }
        return;
      }
      if (message is! Map) return;
      switch (message['type']) {
        case 'opened':
          final session = PamSession._(
            isolate,
            message['sendPort'] as SendPort,
            receivePort,
            subscription,
            closeCompleter,
            pamResultFromMap(message['result'] as Map),
          );
          if (!openCompleter.isCompleted) {
            openCompleter.complete(session);
          }
          break;
        case 'error':
          final result = pamResultFromMap(message['result'] as Map);
          if (!openCompleter.isCompleted) {
            openCompleter.completeError(
              PamException(result.code, result.message, result: result),
            );
          }
          receivePort.close();
          isolate.kill(priority: Isolate.immediate);
          break;
        case 'closed':
          if (!closeCompleter.isCompleted) {
            closeCompleter.complete(
              pamResultFromMap(message['result'] as Map),
            );
          }
          break;
      }
    });
    return openCompleter.future;
  }

  Future<PamResult> close() async {
    if (_closed) return _closeCompleter.future;
    _closed = true;
    _sendPort.send('close');
    try {
      return await _closeCompleter.future.timeout(
        const Duration(seconds: 10),
      );
    } finally {
      await _subscription.cancel();
      _receivePort.close();
      _isolate.kill(priority: Isolate.immediate);
    }
  }

  Future<void> dispose() async {
    if (_closed) return;
    try {
      await close();
    } catch (_) {
      await _subscription.cancel();
      _receivePort.close();
      _isolate.kill(priority: Isolate.immediate);
    }
  }
}

Future<void> _pamSessionMain(List<Object?> args) async {
  final reply = args[0] as SendPort;
  final serviceName = args[1] as String;
  final username = args[2] as String;
  final password = args[3] as String;
  final responses = (args[4] as List).cast<String>();
  final rawItems = (args[5] as Map).cast<String, String>();
  final commands = ReceivePort();
  final bindings = PamBindings();
  final conversation = PamConversation(
    username: username,
    password: password,
    responses: responses,
  );
  PamHandle? handle;
  var credEstablished = false;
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
    code = handle.authenticate();
    if (code != 0) {
      reply.send(_errorMessage(_result(handle, code, conversation)));
      return;
    }
    code = handle.acctMgmt();
    if (code != 0) {
      reply.send(_errorMessage(_result(handle, code, conversation)));
      return;
    }
    code = handle.setCred(pamEstablishCred);
    if (code != 0) {
      reply.send(_errorMessage(_result(handle, code, conversation)));
      return;
    }
    credEstablished = true;
    code = handle.openSession();
    if (code != 0) {
      handle.setCred(pamDeleteCred);
      credEstablished = false;
      reply.send(_errorMessage(_result(handle, code, conversation)));
      return;
    }
    reply.send({
      'type': 'opened',
      'sendPort': commands.sendPort,
      'result': pamResultMap(
        PamResult.success(
          messages: List.unmodifiable(conversation.messages),
          username: handle.getStringItem(PamItemType.user),
        ),
      ),
    });
    await for (final message in commands) {
      if (message == 'close') {
        final closeResult = _closeSession(handle!, conversation);
        credEstablished = false;
        reply.send({
          'type': 'closed',
          'result': pamResultMap(closeResult),
        });
        handle = null;
        break;
      }
    }
  } on PamLibraryException catch (error) {
    reply.send(
      _errorMessage(
        PamResult(
          status: PamStatus.openError,
          code: -1,
          message: error.message,
          messages: List.unmodifiable(conversation.messages),
        ),
      ),
    );
  } on PamException catch (error) {
    reply.send(
      _errorMessage(
        PamResult(
          status: pamStatusFromCode(error.code),
          code: error.code,
          message: error.message,
          messages: List.unmodifiable(conversation.messages),
        ),
      ),
    );
  } catch (_) {
    reply.send(
      _errorMessage(
        PamResult(
          status: PamStatus.unknown,
          code: -1,
          message: 'PAM session failed',
          messages: List.unmodifiable(conversation.messages),
        ),
      ),
    );
  } finally {
    if (credEstablished && handle != null) {
      handle.setCred(pamDeleteCred);
    }
    handle?.end(code);
    commands.close();
  }
}

PamResult _closeSession(
  PamHandle handle,
  PamConversationHandler conversation,
) {
  final resolvedUser = handle.getStringItem(PamItemType.user);
  final closeCode = handle.closeSession();
  final credentialCode = handle.setCred(pamDeleteCred);
  final code = closeCode != 0 ? closeCode : credentialCode;
  final message = handle.message(code);
  final endCode = handle.end(code);
  final finalCode = code != 0 ? code : endCode;
  return PamResult(
    status: pamStatusFromCode(finalCode),
    code: finalCode,
    message: finalCode == code ? message : 'PAM error $finalCode',
    messages: List.unmodifiable(conversation.messages),
    username: resolvedUser,
  );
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

Map<String, Object?> _errorMessage(PamResult result) {
  return {
    'type': 'error',
    'result': pamResultMap(result),
  };
}

Map<String, Object?> pamResultMap(PamResult result) {
  return {
    'status': result.status.name,
    'code': result.code,
    'message': result.message,
    'username': result.username,
    'messages': result.messages
        .map((message) => [message.style.name, message.text])
        .toList(),
  };
}

PamResult pamResultFromMap(Map<Object?, Object?> map) {
  final statusName = map['status']?.toString() ?? PamStatus.unknown.name;
  final status = PamStatus.values.firstWhere(
    (value) => value.name == statusName,
    orElse: () => PamStatus.unknown,
  );
  final messages = <PamMessageInfo>[];
  final rawMessages = map['messages'];
  if (rawMessages is List) {
    for (final entry in rawMessages) {
      if (entry is! List || entry.length < 2) continue;
      final styleName = entry[0]?.toString() ?? PamPromptStyle.unknown.name;
      final style = PamPromptStyle.values.firstWhere(
        (value) => value.name == styleName,
        orElse: () => PamPromptStyle.unknown,
      );
      messages.add(
        PamMessageInfo(style: style, text: entry[1]?.toString() ?? ''),
      );
    }
  }
  return PamResult(
    status: status,
    code: map['code'] is int ? map['code'] as int : 0,
    message: map['message']?.toString() ?? '',
    messages: List.unmodifiable(messages),
    username: map['username']?.toString(),
  );
}
