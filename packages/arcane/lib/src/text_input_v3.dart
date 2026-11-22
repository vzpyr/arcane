import 'dart:async';

import 'bridge.dart';

class TextInputV3EnterEvent {
  final int? viewId;

  const TextInputV3EnterEvent({this.viewId});
}

class TextInputV3LeaveEvent {
  final int? viewId;

  const TextInputV3LeaveEvent({this.viewId});
}

class TextInputV3PreeditEvent {
  final String? text;
  final int cursorBegin;
  final int cursorEnd;

  const TextInputV3PreeditEvent({
    required this.text,
    required this.cursorBegin,
    required this.cursorEnd,
  });
}

class TextInputV3CommitEvent {
  final String? text;

  const TextInputV3CommitEvent({required this.text});
}

class TextInputV3DeleteSurroundingTextEvent {
  final int beforeLength;
  final int afterLength;

  const TextInputV3DeleteSurroundingTextEvent({
    required this.beforeLength,
    required this.afterLength,
  });
}

class TextInputV3DoneEvent {
  final int serial;

  const TextInputV3DoneEvent({required this.serial});
}

class TextInputV3ActionEvent {
  final int action;
  final int serial;

  const TextInputV3ActionEvent({required this.action, required this.serial});
}

class TextInputV3LanguageEvent {
  final String language;

  const TextInputV3LanguageEvent({required this.language});
}

class TextInputV3PreeditHintEvent {
  final int start;
  final int end;
  final int hint;

  const TextInputV3PreeditHintEvent({
    required this.start,
    required this.end,
    required this.hint,
  });
}

class TextInputV3State {
  final bool supported;
  final bool created;
  final bool enabled;
  final bool wantsEnabled;
  final int? viewId;
  final int contentHint;
  final int contentPurpose;
  final String? language;
  final TextInputV3PreeditEvent? preedit;

  const TextInputV3State({
    required this.supported,
    required this.created,
    required this.enabled,
    required this.wantsEnabled,
    required this.viewId,
    required this.contentHint,
    required this.contentPurpose,
    required this.language,
    required this.preedit,
  });

  factory TextInputV3State.fromMap(Map<dynamic, dynamic> map) {
    final rawPreedit = map['preedit'];
    TextInputV3PreeditEvent? preedit;
    if (rawPreedit is Map) {
      preedit = TextInputV3PreeditEvent(
        text: rawPreedit['text'] as String?,
        cursorBegin: (rawPreedit['cursorBegin'] as num?)?.toInt() ?? -1,
        cursorEnd: (rawPreedit['cursorEnd'] as num?)?.toInt() ?? -1,
      );
    }
    return TextInputV3State(
      supported: map['supported'] as bool? ?? false,
      created: map['created'] as bool? ?? false,
      enabled: map['enabled'] as bool? ?? false,
      wantsEnabled: map['wantsEnabled'] as bool? ?? false,
      viewId: (map['viewId'] as num?)?.toInt(),
      contentHint: (map['contentHint'] as num?)?.toInt() ?? 0,
      contentPurpose: (map['contentPurpose'] as num?)?.toInt() ?? 0,
      language: map['language'] as String?,
      preedit: preedit,
    );
  }
}

class TextInputV3 {
  static final TextInputV3 instance = TextInputV3._();

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  void _track(StreamSubscription<dynamic> subscription) {
    _subscriptions.add(subscription);
  }

  final StreamController<TextInputV3EnterEvent> _enterController =
      StreamController<TextInputV3EnterEvent>.broadcast();
  final StreamController<TextInputV3LeaveEvent> _leaveController =
      StreamController<TextInputV3LeaveEvent>.broadcast();
  final StreamController<TextInputV3PreeditEvent> _preeditController =
      StreamController<TextInputV3PreeditEvent>.broadcast();
  final StreamController<TextInputV3CommitEvent> _commitController =
      StreamController<TextInputV3CommitEvent>.broadcast();
  final StreamController<TextInputV3DeleteSurroundingTextEvent>
      _deleteController =
      StreamController<TextInputV3DeleteSurroundingTextEvent>.broadcast();
  final StreamController<TextInputV3DoneEvent> _doneController =
      StreamController<TextInputV3DoneEvent>.broadcast();
  final StreamController<TextInputV3ActionEvent> _actionController =
      StreamController<TextInputV3ActionEvent>.broadcast();
  final StreamController<TextInputV3LanguageEvent> _languageController =
      StreamController<TextInputV3LanguageEvent>.broadcast();
  final StreamController<TextInputV3PreeditHintEvent> _preeditHintController =
      StreamController<TextInputV3PreeditHintEvent>.broadcast();

  bool _supported = false;
  bool _initialized = false;

  TextInputV3._() {
    final bridge = ShellBridge.instance;
    _track(bridge.onEventNamed('textInputV3.enter').listen((event) {
      _enterController.add(TextInputV3EnterEvent(
        viewId: (event.data?['viewId'] as num?)?.toInt(),
      ));
    }));
    _track(bridge.onEventNamed('textInputV3.leave').listen((event) {
      _leaveController.add(TextInputV3LeaveEvent(
        viewId: (event.data?['viewId'] as num?)?.toInt(),
      ));
    }));
    _track(bridge.onEventNamed('textInputV3.preedit').listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      _preeditController.add(TextInputV3PreeditEvent(
        text: data['text'] as String?,
        cursorBegin: (data['cursorBegin'] as num?)?.toInt() ?? -1,
        cursorEnd: (data['cursorEnd'] as num?)?.toInt() ?? -1,
      ));
    }));
    _track(bridge.onEventNamed('textInputV3.commit').listen((event) {
      _commitController.add(TextInputV3CommitEvent(
        text: event.data?['text'] as String?,
      ));
    }));
    _track(bridge
        .onEventNamed('textInputV3.deleteSurroundingText')
        .listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      _deleteController.add(TextInputV3DeleteSurroundingTextEvent(
        beforeLength: (data['beforeLength'] as num?)?.toInt() ?? 0,
        afterLength: (data['afterLength'] as num?)?.toInt() ?? 0,
      ));
    }));
    _track(bridge.onEventNamed('textInputV3.done').listen((event) {
      _doneController.add(TextInputV3DoneEvent(
        serial: (event.data?['serial'] as num?)?.toInt() ?? 0,
      ));
    }));
    _track(bridge.onEventNamed('textInputV3.action').listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      _actionController.add(TextInputV3ActionEvent(
        action: (data['action'] as num?)?.toInt() ?? 0,
        serial: (data['serial'] as num?)?.toInt() ?? 0,
      ));
    }));
    _track(bridge.onEventNamed('textInputV3.language').listen((event) {
      _languageController.add(TextInputV3LanguageEvent(
        language: event.data?['language'] as String? ?? '',
      ));
    }));
    _track(bridge.onEventNamed('textInputV3.preeditHint').listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      _preeditHintController.add(TextInputV3PreeditHintEvent(
        start: (data['start'] as num?)?.toInt() ?? 0,
        end: (data['end'] as num?)?.toInt() ?? 0,
        hint: (data['hint'] as num?)?.toInt() ?? 0,
      ));
    }));
    unawaited(refresh());
  }

  bool get supported => _supported;
  bool get isInitialized => _initialized;

  Stream<TextInputV3EnterEvent> get onEnter => _enterController.stream;
  Stream<TextInputV3LeaveEvent> get onLeave => _leaveController.stream;
  Stream<TextInputV3PreeditEvent> get onPreedit => _preeditController.stream;
  Stream<TextInputV3CommitEvent> get onCommit => _commitController.stream;
  Stream<TextInputV3DeleteSurroundingTextEvent> get onDeleteSurroundingText =>
      _deleteController.stream;
  Stream<TextInputV3DoneEvent> get onDone => _doneController.stream;
  Stream<TextInputV3ActionEvent> get onAction => _actionController.stream;
  Stream<TextInputV3LanguageEvent> get onLanguage => _languageController.stream;
  Stream<TextInputV3PreeditHintEvent> get onPreeditHint =>
      _preeditHintController.stream;

  Future<TextInputV3State> refresh() async {
    final info = await ShellBridge.instance.textInputV3GetState();
    _supported = info['supported'] as bool? ?? false;
    _initialized = true;
    return TextInputV3State.fromMap(info);
  }

  Future<bool> create() => ShellBridge.instance.textInputV3Create();

  Future<void> enable() => ShellBridge.instance.textInputV3Enable();

  Future<void> disable() => ShellBridge.instance.textInputV3Disable();

  Future<void> setSurroundingText(String text, int cursor, int anchor) {
    return ShellBridge.instance
        .textInputV3SetSurroundingText(text, cursor, anchor);
  }

  Future<void> setTextChangeCause(int cause) {
    return ShellBridge.instance.textInputV3SetTextChangeCause(cause);
  }

  Future<void> setContentType(int hint, int purpose) {
    return ShellBridge.instance.textInputV3SetContentType(hint, purpose);
  }

  Future<void> setCursorRectangle(int x, int y, int width, int height) {
    return ShellBridge.instance
        .textInputV3SetCursorRectangle(x, y, width, height);
  }

  Future<void> commit() => ShellBridge.instance.textInputV3Commit();

  Future<void> setAvailableActions(List<int> actions) {
    return ShellBridge.instance.textInputV3SetAvailableActions(actions);
  }

  Future<void> showInputPanel() =>
      ShellBridge.instance.textInputV3ShowInputPanel();

  Future<void> hideInputPanel() =>
      ShellBridge.instance.textInputV3HideInputPanel();

  Future<void> destroy() => ShellBridge.instance.textInputV3Destroy();

  Future<void> destroyManager() =>
      ShellBridge.instance.textInputV3DestroyManager();

  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await _enterController.close();
    await _leaveController.close();
    await _preeditController.close();
    await _commitController.close();
    await _deleteController.close();
    await _doneController.close();
    await _actionController.close();
    await _languageController.close();
    await _preeditHintController.close();
  }
}
