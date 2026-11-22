import 'dart:isolate';

import 'pam_bindings.dart';
import 'pam_models.dart';
import 'pam_session.dart';

class _PamAuthRequest {
  final String serviceName;
  final String username;
  final String password;
  final List<String> responses;

  const _PamAuthRequest({
    required this.serviceName,
    required this.username,
    required this.password,
    required this.responses,
  });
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
  }) {
    final request = _PamAuthRequest(
      serviceName: serviceName ?? this.serviceName,
      username: username,
      password: password,
      responses: responses ?? const [],
    );
    return Isolate.run(() => _authenticate(request));
  }

  Future<PamSession> openSession({
    required String username,
    required String password,
    String? serviceName,
    List<String>? responses,
  }) {
    return PamSession.open(
      username: username,
      password: password,
      serviceName: serviceName ?? this.serviceName,
      responses: responses,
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

PamResult _result(
  PamHandle handle,
  int code,
  PamConversation conversation,
) {
  return PamResult(
    status: pamStatusFromCode(code),
    code: code,
    message: handle.message(code),
    messages: List.unmodifiable(conversation.messages),
  );
}
