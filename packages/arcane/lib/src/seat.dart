import 'dart:async';

import 'bridge.dart';

class SeatInfo {
  final String? name;
  final int capabilities;
  final bool pointer;
  final bool keyboard;
  final bool touch;

  const SeatInfo({
    required this.name,
    required this.capabilities,
    required this.pointer,
    required this.keyboard,
    required this.touch,
  });
}

class Seat {
  static final Seat instance = Seat._();

  Seat._();

  Stream<SeatInfo> get onInfo =>
      ShellBridge.instance.onEventNamed('seat.info').map((event) {
        final data = event.data ?? const <String, dynamic>{};
        return SeatInfo(
          name: data['name'] as String?,
          capabilities: (data['capabilities'] as num?)?.toInt() ?? 0,
          pointer: data['pointer'] as bool? ?? false,
          keyboard: data['keyboard'] as bool? ?? false,
          touch: data['touch'] as bool? ?? false,
        );
      });

  Stream<void> get onRemoved =>
      ShellBridge.instance.onEventNamed('seat.removed').map((_) {});
}
