import 'dart:async';

import 'bridge.dart';

class KeyboardFocusChange {
  final int? viewId;
  final int serial;

  const KeyboardFocusChange({required this.viewId, required this.serial});
}

class KeyboardEnter {
  final int viewId;
  final int serial;
  final List<int> rawKeys;
  final List<int> keysyms;

  const KeyboardEnter({
    required this.viewId,
    required this.serial,
    required this.rawKeys,
    required this.keysyms,
  });
}

class KeyboardLeave {
  final int viewId;
  final int serial;

  const KeyboardLeave({required this.viewId, required this.serial});
}

class KeyboardKeyEvent {
  final int serial;
  final int time;
  final int key;
  final int keysym;
  final String state;
  final String? utf8;

  const KeyboardKeyEvent({
    required this.serial,
    required this.time,
    required this.key,
    required this.keysym,
    required this.state,
    required this.utf8,
  });
}

class KeyboardModifiers {
  final int serial;
  final int depressed;
  final int latched;
  final int locked;
  final int group;
  final bool ctrl;
  final bool alt;
  final bool shift;
  final bool capsLock;
  final bool logo;
  final bool numLock;

  const KeyboardModifiers({
    required this.serial,
    required this.depressed,
    required this.latched,
    required this.locked,
    required this.group,
    required this.ctrl,
    required this.alt,
    required this.shift,
    required this.capsLock,
    required this.logo,
    required this.numLock,
  });
}

class KeyboardRepeatInfo {
  final int rate;
  final int delay;

  const KeyboardRepeatInfo({required this.rate, required this.delay});
}

class KeyboardKeymap {
  final String format;
  final int size;
  final String keymap;

  const KeyboardKeymap({
    required this.format,
    required this.size,
    required this.keymap,
  });
}

class Keyboard {
  static final Keyboard instance = Keyboard._();

  Keyboard._();

  Stream<KeyboardFocusChange> get onFocusChanged =>
      ShellBridge.instance.onEventNamed('keyboardFocusChanged').map((event) {
        final data = event.data ?? const <String, dynamic>{};
        return KeyboardFocusChange(
          viewId: (data['viewId'] as num?)?.toInt(),
          serial: (data['serial'] as num?)?.toInt() ?? 0,
        );
      });

  Stream<KeyboardEnter> get onEnter =>
      ShellBridge.instance.onEventNamed('keyboard.enter').map((event) {
        final data = event.data ?? const <String, dynamic>{};
        return KeyboardEnter(
          viewId: (data['viewId'] as num?)?.toInt() ?? 0,
          serial: (data['serial'] as num?)?.toInt() ?? 0,
          rawKeys: (data['rawKeys'] as List?)
                  ?.whereType<num>()
                  .map((e) => e.toInt())
                  .toList(growable: false) ??
              const [],
          keysyms: (data['keysyms'] as List?)
                  ?.whereType<num>()
                  .map((e) => e.toInt())
                  .toList(growable: false) ??
              const [],
        );
      });

  Stream<KeyboardLeave> get onLeave =>
      ShellBridge.instance.onEventNamed('keyboard.leave').map((event) {
        final data = event.data ?? const <String, dynamic>{};
        return KeyboardLeave(
          viewId: (data['viewId'] as num?)?.toInt() ?? 0,
          serial: (data['serial'] as num?)?.toInt() ?? 0,
        );
      });

  Stream<KeyboardKeyEvent> get onKey =>
      ShellBridge.instance.onEventNamed('keyboard.key').map((event) {
        final data = event.data ?? const <String, dynamic>{};
        return KeyboardKeyEvent(
          serial: (data['serial'] as num?)?.toInt() ?? 0,
          time: (data['time'] as num?)?.toInt() ?? 0,
          key: (data['key'] as num?)?.toInt() ?? 0,
          keysym: (data['keysym'] as num?)?.toInt() ?? 0,
          state: data['state'] as String? ?? 'pressed',
          utf8: data['utf8'] as String?,
        );
      });

  Stream<KeyboardModifiers> get onModifiers =>
      ShellBridge.instance.onEventNamed('keyboard.modifiers').map((event) {
        final data = event.data ?? const <String, dynamic>{};
        return KeyboardModifiers(
          serial: (data['serial'] as num?)?.toInt() ?? 0,
          depressed: (data['depressed'] as num?)?.toInt() ?? 0,
          latched: (data['latched'] as num?)?.toInt() ?? 0,
          locked: (data['locked'] as num?)?.toInt() ?? 0,
          group: (data['group'] as num?)?.toInt() ?? 0,
          ctrl: data['ctrl'] as bool? ?? false,
          alt: data['alt'] as bool? ?? false,
          shift: data['shift'] as bool? ?? false,
          capsLock: data['capsLock'] as bool? ?? false,
          logo: data['logo'] as bool? ?? false,
          numLock: data['numLock'] as bool? ?? false,
        );
      });

  Stream<KeyboardRepeatInfo> get onRepeatInfo =>
      ShellBridge.instance.onEventNamed('keyboard.repeatInfo').map((event) {
        final data = event.data ?? const <String, dynamic>{};
        return KeyboardRepeatInfo(
          rate: (data['rate'] as num?)?.toInt() ?? 0,
          delay: (data['delay'] as num?)?.toInt() ?? 0,
        );
      });

  Stream<KeyboardKeymap> get onKeymap =>
      ShellBridge.instance.onEventNamed('keyboard.keymap').map((event) {
        final data = event.data ?? const <String, dynamic>{};
        return KeyboardKeymap(
          format: data['format'] as String? ?? 'xkb-v1',
          size: (data['size'] as num?)?.toInt() ?? 0,
          keymap: data['keymap'] as String? ?? '',
        );
      });
}
