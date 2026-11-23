class HyprlandException implements Exception {
  const HyprlandException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() {
    final detail = cause == null ? '' : ' ($cause)';
    return 'HyprlandException: $message$detail';
  }
}

class HyprlandUnavailableException extends HyprlandException {
  const HyprlandUnavailableException({String? message, Object? cause})
      : super(message ?? 'Hyprland IPC is not available', cause: cause);
}

class HyprlandIpcException extends HyprlandException {
  const HyprlandIpcException(
    String message, {
    this.command,
    Object? cause,
  }) : super(message, cause: cause);

  final String? command;

  @override
  String toString() {
    final detail = cause == null ? '' : ' ($cause)';
    final target = command == null ? '' : ' [$command]';
    return 'HyprlandIpcException$target: $message$detail';
  }
}
