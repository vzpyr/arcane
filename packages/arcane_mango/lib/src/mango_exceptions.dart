class MangoException implements Exception {
  const MangoException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() {
    final detail = cause == null ? '' : ' ($cause)';
    return 'MangoException: $message$detail';
  }
}

class MangoUnavailableException extends MangoException {
  const MangoUnavailableException({String? message, Object? cause})
      : super(message ?? 'Mango IPC is not available', cause: cause);
}

class MangoIpcException extends MangoException {
  const MangoIpcException(
    String message, {
    this.command,
    Object? cause,
  }) : super(message, cause: cause);

  final String? command;

  @override
  String toString() {
    final detail = cause == null ? '' : ' ($cause)';
    final target = command == null ? '' : ' [$command]';
    return 'MangoIpcException$target: $message$detail';
  }
}
