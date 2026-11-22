import 'package:dbus/dbus.dart';

class ArcaneServiceException implements Exception {
  const ArcaneServiceException(
    this.message, {
    this.busName,
    this.interfaceName,
    this.cause,
  });

  final String message;
  final String? busName;
  final String? interfaceName;
  final Object? cause;

  @override
  String toString() {
    final target = busName == null ? '' : ' [$busName]';
    final detail = cause == null ? '' : ' ($cause)';
    return 'ArcaneServiceException$target: $message$detail';
  }
}

class ArcaneServiceUnavailableException extends ArcaneServiceException {
  const ArcaneServiceUnavailableException(
    String busName, {
    String? interfaceName,
    String? message,
    Object? cause,
  }) : super(
          message ?? 'Service $busName is not available',
          busName: busName,
          interfaceName: interfaceName,
          cause: cause,
        );
}

class ArcaneServiceConflictException extends ArcaneServiceException {
  const ArcaneServiceConflictException(
    String busName, {
    String? interfaceName,
    String? message,
    Object? cause,
  }) : super(
          message ?? 'Bus name $busName is already owned by another process',
          busName: busName,
          interfaceName: interfaceName,
          cause: cause,
        );
}

void ensureServiceAvailable(bool available, String busName) {
  if (!available) throw ArcaneServiceUnavailableException(busName);
}

Future<T> mapServiceErrors<T>(
  Future<T> Function() action, {
  required String busName,
  String? interfaceName,
}) async {
  try {
    return await action();
  } on ArcaneServiceException {
    rethrow;
  } on DBusServiceUnknownException catch (error) {
    throw ArcaneServiceUnavailableException(
      busName,
      interfaceName: interfaceName,
      cause: error,
    );
  } on DBusMethodResponseException catch (error) {
    throw ArcaneServiceException(
      error.errorName,
      busName: busName,
      interfaceName: interfaceName,
      cause: error,
    );
  } on DBusClosedException catch (error) {
    throw ArcaneServiceUnavailableException(
      busName,
      interfaceName: interfaceName,
      cause: error,
    );
  }
}
