enum PamStatus {
  success,
  openError,
  symbolError,
  serviceError,
  systemError,
  bufferError,
  permissionDenied,
  authError,
  credentialsInsufficient,
  authInfoUnavailable,
  userUnknown,
  maxTries,
  newAuthenticatorRequired,
  accountExpired,
  sessionError,
  credentialsUnavailable,
  credentialsExpired,
  credentialsError,
  noModuleData,
  conversationError,
  authenticatorError,
  authenticatorRecoveryError,
  authenticatorLockBusy,
  authenticatorDisableAging,
  tryAgain,
  ignore,
  abort,
  authenticatorExpired,
  moduleUnknown,
  badItem,
  conversationAgain,
  incomplete,
  unknown,
}

PamStatus pamStatusFromCode(int code) {
  return switch (code) {
    0 => PamStatus.success,
    1 => PamStatus.openError,
    2 => PamStatus.symbolError,
    3 => PamStatus.serviceError,
    4 => PamStatus.systemError,
    5 => PamStatus.bufferError,
    6 => PamStatus.permissionDenied,
    7 => PamStatus.authError,
    8 => PamStatus.credentialsInsufficient,
    9 => PamStatus.authInfoUnavailable,
    10 => PamStatus.userUnknown,
    11 => PamStatus.maxTries,
    12 => PamStatus.newAuthenticatorRequired,
    13 => PamStatus.accountExpired,
    14 => PamStatus.sessionError,
    15 => PamStatus.credentialsUnavailable,
    16 => PamStatus.credentialsExpired,
    17 => PamStatus.credentialsError,
    18 => PamStatus.noModuleData,
    19 => PamStatus.conversationError,
    20 => PamStatus.authenticatorError,
    21 => PamStatus.authenticatorRecoveryError,
    22 => PamStatus.authenticatorLockBusy,
    23 => PamStatus.authenticatorDisableAging,
    24 => PamStatus.tryAgain,
    25 => PamStatus.ignore,
    26 => PamStatus.abort,
    27 => PamStatus.authenticatorExpired,
    28 => PamStatus.moduleUnknown,
    29 => PamStatus.badItem,
    30 => PamStatus.conversationAgain,
    31 => PamStatus.incomplete,
    _ => PamStatus.unknown,
  };
}

enum PamPromptStyle {
  echoOff,
  echoOn,
  error,
  textInfo,
  binary,
  unknown,
}

PamPromptStyle pamPromptStyleFromCode(int code) {
  return switch (code) {
    1 => PamPromptStyle.echoOff,
    2 => PamPromptStyle.echoOn,
    3 => PamPromptStyle.error,
    4 => PamPromptStyle.textInfo,
    7 => PamPromptStyle.binary,
    _ => PamPromptStyle.unknown,
  };
}

enum PamItemType {
  service(1),
  user(2),
  tty(3),
  rhost(4),
  ruser(8),
  userPrompt(9),
  xdisplay(11);

  const PamItemType(this.code);

  final int code;
}

class PamMessageInfo {
  final PamPromptStyle style;
  final String text;

  const PamMessageInfo({required this.style, required this.text});

  bool get isPrompt =>
      style == PamPromptStyle.echoOff || style == PamPromptStyle.echoOn;

  bool get isError => style == PamPromptStyle.error;

  bool get isInfo => style == PamPromptStyle.textInfo;
}

sealed class PamAuthEvent {
  const PamAuthEvent();
}

final class PamPromptEvent extends PamAuthEvent {
  const PamPromptEvent({
    required this.prompt,
    required this.echoOn,
  });

  final String prompt;
  final bool echoOn;
}

final class PamInfoEvent extends PamAuthEvent {
  const PamInfoEvent(this.message);

  final String message;
}

final class PamErrorEvent extends PamAuthEvent {
  const PamErrorEvent(this.message);

  final String message;
}

final class PamCompletedEvent extends PamAuthEvent {
  const PamCompletedEvent(this.result);

  final PamResult result;
}

class PamResult {
  final PamStatus status;
  final int code;
  final String message;
  final List<PamMessageInfo> messages;
  final String? username;

  const PamResult({
    required this.status,
    required this.code,
    required this.message,
    this.messages = const [],
    this.username,
  });

  bool get isSuccess => status == PamStatus.success;

  const PamResult.success({
    this.messages = const [],
    this.username,
  })  : status = PamStatus.success,
        code = 0,
        message = 'Success';
}

class PamLibraryException implements Exception {
  const PamLibraryException(this.message);

  final String message;

  @override
  String toString() => 'PamLibraryException: $message';
}

class PamException implements Exception {
  final int code;
  final String message;
  final PamResult? result;

  const PamException(this.code, this.message, {this.result});

  @override
  String toString() => 'PamException($code): $message';
}
