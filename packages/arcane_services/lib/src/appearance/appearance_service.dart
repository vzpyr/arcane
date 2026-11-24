import 'dart:async';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/dbus_values.dart';

enum AppearanceColorScheme {
  noPreference,
  preferDark,
  preferLight,
  unknown,
}

AppearanceColorScheme appearanceColorSchemeFromValue(int? value) {
  return switch (value) {
    0 => AppearanceColorScheme.noPreference,
    1 => AppearanceColorScheme.preferDark,
    2 => AppearanceColorScheme.preferLight,
    _ => AppearanceColorScheme.unknown,
  };
}

class AppearanceAccentColor {
  final double red;
  final double green;
  final double blue;

  const AppearanceAccentColor({
    required this.red,
    required this.green,
    required this.blue,
  });

  static AppearanceAccentColor? fromNative(Object? value) {
    if (value is! List || value.length < 3) {
      return null;
    }
    final red = nativeDouble(value[0]);
    final green = nativeDouble(value[1]);
    final blue = nativeDouble(value[2]);
    if (red == null || green == null || blue == null) {
      return null;
    }
    if (!_isValidChannel(red) ||
        !_isValidChannel(green) ||
        !_isValidChannel(blue)) {
      return null;
    }
    return AppearanceAccentColor(
      red: red,
      green: green,
      blue: blue,
    );
  }

  static bool _isValidChannel(double value) {
    return value.isFinite && value >= 0.0 && value <= 1.0;
  }
}

class AppearanceState {
  final AppearanceColorScheme colorScheme;
  final AppearanceAccentColor? accentColor;
  final int? contrast;

  const AppearanceState({
    required this.colorScheme,
    this.accentColor,
    this.contrast,
  });

  const AppearanceState.empty()
      : colorScheme = AppearanceColorScheme.unknown,
        accentColor = null,
        contrast = null;

  bool get isDark => colorScheme == AppearanceColorScheme.preferDark;

  bool get isLight => colorScheme == AppearanceColorScheme.preferLight;
}

class AppearanceService {
  AppearanceService({ArcaneBus? bus}) : _bus = bus ?? ArcaneBus();

  static const busName = 'org.freedesktop.portal.Desktop';
  static const _objectPath =
      DBusObjectPath.unchecked('/org/freedesktop/portal/desktop');
  static const interfaceName = 'org.freedesktop.portal.Settings';
  static const appearanceNamespace = 'org.freedesktop.appearance';

  final ArcaneBus _bus;
  final StreamController<AppearanceState> _controller =
      StreamController<AppearanceState>.broadcast();

  late final DBusRemoteObject _object = DBusRemoteObject(
    _bus.session,
    name: busName,
    path: _objectPath,
  );

  StreamSubscription<DBusSignal>? _subscription;
  StreamSubscription<bool>? _nameSubscription;
  AppearanceState _state = const AppearanceState.empty();
  bool _started = false;
  bool _available = false;

  AppearanceState get state => _state;

  AppearanceColorScheme get colorScheme => _state.colorScheme;

  AppearanceAccentColor? get accentColor => _state.accentColor;

  int? get contrast => _state.contrast;

  bool get isDark => _state.isDark;

  bool get isLight => _state.isLight;

  Stream<AppearanceState> get onChanged => _controller.stream;

  bool get isAvailable => _available;

  String get objectPath => _objectPath.value;

  DBusRemoteObject get rawObject => _object;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _available = await _bus.hasSessionName(busName);
    _nameSubscription = _bus.watchSessionName(busName, (present) {
      _available = present;
      if (present) {
        unawaited(refresh());
      } else {
        _state = const AppearanceState.empty();
        if (!_controller.isClosed) _controller.add(_state);
      }
    });
    _subscription = DBusSignalStream(
      _bus.session,
      sender: busName,
      path: _objectPath,
      interface: interfaceName,
      name: 'SettingChanged',
    ).listen(
      _handleSettingChanged,
      onError: (Object error) {},
    );
    if (_available) await refresh();
  }

  Future<void> refresh() async {
    try {
      final reply = await _object.callMethod(
        interfaceName,
        'ReadAll',
        [
          DBusArray.string([appearanceNamespace]),
        ],
        replySignature: DBusSignature('a{sa{sv}}'),
      );
      final raw = reply.returnValues.isEmpty ? null : reply.returnValues.first;
      if (raw is! DBusDict) {
        _state = const AppearanceState.empty();
      } else {
        var values = <String, DBusValue>{};
        for (final entry in raw.children.entries) {
          if (entry.key.asString() == appearanceNamespace) {
            values = entry.value.asStringVariantDict();
            break;
          }
        }
        _state = _stateFromValues(values);
      }
    } on DBusMethodResponseException {
      _state = const AppearanceState.empty();
    }
    if (!_controller.isClosed) _controller.add(_state);
  }

  void _handleSettingChanged(DBusSignal signal) {
    if (signal.values.length < 3) return;
    if (stringValue(signal.values[0]) != appearanceNamespace) return;
    final key = stringValue(signal.values[1]);
    if (key == null) return;
    final value = unwrapVariant(signal.values[2]);
    _state = AppearanceState(
      colorScheme: key == 'color-scheme'
          ? appearanceColorSchemeFromValue(intValue(value))
          : _state.colorScheme,
      accentColor: key == 'accent-color'
          ? AppearanceAccentColor.fromNative(nativeValue(value))
          : _state.accentColor,
      contrast: key == 'contrast' ? intValue(value) : _state.contrast,
    );
    if (!_controller.isClosed) _controller.add(_state);
  }

  AppearanceState _stateFromValues(Map<String, DBusValue> values) {
    return AppearanceState(
      colorScheme: appearanceColorSchemeFromValue(
        intValue(values['color-scheme']),
      ),
      accentColor: values['accent-color'] == null
          ? null
          : AppearanceAccentColor.fromNative(
              nativeValue(values['accent-color']),
            ),
      contrast: intValue(values['contrast']),
    );
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    await _nameSubscription?.cancel();
    _nameSubscription = null;
    await _subscription?.cancel();
    _subscription = null;
  }

  Future<void> dispose() async {
    await stop();
    await _controller.close();
  }
}
