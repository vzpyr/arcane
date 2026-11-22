class PipewireException implements Exception {
  const PipewireException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() {
    if (cause == null) return 'PipewireException: $message';
    return 'PipewireException: $message ($cause)';
  }
}

class PipewireLibraryException extends PipewireException {
  const PipewireLibraryException(super.message, {super.cause});
}

class PipewireUnavailableException extends PipewireException {
  const PipewireUnavailableException(super.message, {super.cause});
}

class PipewireCommandException extends PipewireException {
  const PipewireCommandException(super.message, {super.cause});
}
