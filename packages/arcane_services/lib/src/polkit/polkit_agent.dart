import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/arcane_exceptions.dart';
import '../core/dbus_values.dart';
import 'polkit_service.dart';

typedef PolkitAuthenticationHandler = Future<PolkitIdentity?> Function(
  PolkitAuthenticationRequest request,
);

sealed class PolkitHelperEvent {
  const PolkitHelperEvent();
}

final class PolkitHelperPrompt extends PolkitHelperEvent {
  const PolkitHelperPrompt({
    required this.prompt,
    required this.echoOn,
  });

  final String prompt;
  final bool echoOn;
}

final class PolkitHelperInfo extends PolkitHelperEvent {
  const PolkitHelperInfo(this.message);

  final String message;
}

final class PolkitHelperError extends PolkitHelperEvent {
  const PolkitHelperError(this.message);

  final String message;
}

final class PolkitHelperCompleted extends PolkitHelperEvent {
  const PolkitHelperCompleted({
    required this.gainedAuthorization,
    this.cancelled = false,
    this.exitCode,
  });

  final bool gainedAuthorization;
  final bool cancelled;
  final int? exitCode;
}

class PolkitAgentHelperSession {
  PolkitAgentHelperSession({
    required this.username,
    required this.cookie,
    this.locale,
    this.socketPath = defaultSocketPath,
    this.helperPaths = defaultHelperPaths,
  });

  static const String defaultSocketPath = '/run/polkit/agent-helper.socket';
  static const List<String> defaultHelperPaths = [
    '/usr/lib/polkit-1/polkit-agent-helper-1',
    '/usr/libexec/polkit-agent-helper-1',
    '/usr/lib/policykit-1/polkit-agent-helper-1',
  ];

  final String username;
  final String cookie;
  final String? locale;
  final String socketPath;
  final List<String> helperPaths;

  final StreamController<PolkitHelperEvent> _eventsController =
      StreamController<PolkitHelperEvent>.broadcast();

  Process? _process;
  Socket? _socket;
  StreamSubscription<String>? _lineSub;
  StreamSubscription<List<int>>? _stderrSub;
  bool _started = false;
  bool _completed = false;
  bool _cancelled = false;
  bool _gainedAuthorization = false;

  Stream<PolkitHelperEvent> get events => _eventsController.stream;

  bool get isCompleted => _completed;

  bool get isCancelled => _cancelled;

  static String? findHelperBinary([
    List<String> paths = defaultHelperPaths,
  ]) {
    for (final candidate in paths) {
      final file = File(candidate);
      if (file.existsSync()) return candidate;
    }
    return null;
  }

  Future<void> start() async {
    if (_started) return;
    _started = true;

    final connectedSocket = await _tryConnectSocket();
    if (connectedSocket != null) {
      _socket = connectedSocket;
      _lineSub = utf8.decoder
          .bind(connectedSocket)
          .transform(const LineSplitter())
          .listen(
            _handleHelperLine,
            onError: (_) => _finish(exitCode: -1),
            onDone: () => _finish(exitCode: _gainedAuthorization ? 0 : 1),
          );
      connectedSocket.write('$username\n$cookie\n');
      await connectedSocket.flush();
      return;
    }

    final binary = findHelperBinary(helperPaths);
    if (binary == null) {
      throw const ArcaneServiceException(
        'Polkit authentication helper binary was not found',
        busName: PolkitService.busName,
        interfaceName: PolkitService.agentInterface,
      );
    }

    final env = <String, String>{};
    if (locale != null && locale!.isNotEmpty) {
      env['LANG'] = locale!;
      env['LC_MESSAGES'] = locale!;
    } else {
      for (final key in const ['LANG', 'LANGUAGE', 'LC_MESSAGES']) {
        final value = Platform.environment[key];
        if (value != null && value.isNotEmpty) {
          env[key] = value;
        }
      }
    }

    final process = await Process.start(
      binary,
      [username],
      environment: env,
    );
    _process = process;
    final stdoutDone = Completer<void>();
    _lineSub = utf8.decoder
        .bind(process.stdout)
        .transform(const LineSplitter())
        .listen(
      _handleHelperLine,
      onError: (_) {
        if (!stdoutDone.isCompleted) {
          stdoutDone.complete();
        }
      },
      onDone: () {
        if (!stdoutDone.isCompleted) {
          stdoutDone.complete();
        }
      },
    );
    _stderrSub = process.stderr.listen((_) {});
    unawaited(
      process.exitCode.then((code) async {
        if (!_cancelled && !_completed) {
          await stdoutDone.future.timeout(
            const Duration(milliseconds: 250),
            onTimeout: () {},
          );
        }
        _finish(exitCode: code);
      }),
    );
    process.stdin.write('$cookie\n');
    await process.stdin.flush();
  }

  Future<Socket?> _tryConnectSocket() async {
    if (socketPath.isEmpty) return null;
    try {
      final type = await FileSystemEntity.type(socketPath);
      if (type == FileSystemEntityType.notFound) return null;
      return await Socket.connect(
        InternetAddress(socketPath, type: InternetAddressType.unix),
        0,
      );
    } catch (_) {
      return null;
    }
  }

  void _handleHelperLine(String line) {
    if (_completed || _cancelled || _eventsController.isClosed) return;
    if (line.startsWith('PAM_PROMPT_ECHO_OFF')) {
      final raw = line.length > 20 ? line.substring(20) : '';
      _eventsController.add(
        PolkitHelperPrompt(
          prompt: _unescapeHelperText(raw),
          echoOn: false,
        ),
      );
      return;
    }
    if (line.startsWith('PAM_PROMPT_ECHO_ON')) {
      final raw = line.length > 19 ? line.substring(19) : '';
      _eventsController.add(
        PolkitHelperPrompt(
          prompt: _unescapeHelperText(raw),
          echoOn: true,
        ),
      );
      return;
    }
    if (line.startsWith('PAM_ERROR_MSG')) {
      final raw = line.length > 14 ? line.substring(14) : '';
      _eventsController.add(
        PolkitHelperError(_unescapeHelperText(raw)),
      );
      return;
    }
    if (line.startsWith('PAM_TEXT_INFO')) {
      final raw = line.length > 14 ? line.substring(14) : '';
      _eventsController.add(
        PolkitHelperInfo(_unescapeHelperText(raw)),
      );
      return;
    }
    if (line == 'SUCCESS') {
      _gainedAuthorization = true;
      return;
    }
    if (line == 'FAILURE') {
      _gainedAuthorization = false;
    }
  }

  Future<void> respond(String response) async {
    if (_completed || _cancelled) return;
    final sanitized = response.replaceAll(RegExp(r'[\r\n]'), '');
    final socket = _socket;
    if (socket != null) {
      socket.write('$sanitized\n');
      await socket.flush();
      return;
    }
    final process = _process;
    if (process != null) {
      process.stdin.write('$sanitized\n');
      await process.stdin.flush();
    }
  }

  Future<void> cancel() async {
    if (_completed || _cancelled) return;
    _cancelled = true;
    _gainedAuthorization = false;
    final socket = _socket;
    _socket = null;
    if (socket != null) {
      socket.destroy();
    }
    final process = _process;
    _process = null;
    if (process != null) {
      process.kill();
      try {
        await process.stdin.close();
      } catch (_) {}
    }
    _finish();
  }

  void _finish({int? exitCode}) {
    if (_completed) return;
    _completed = true;
    unawaited(_lineSub?.cancel());
    _lineSub = null;
    unawaited(_stderrSub?.cancel());
    _stderrSub = null;
    _socket = null;
    _process = null;
    if (!_eventsController.isClosed) {
      _eventsController.add(
        PolkitHelperCompleted(
          gainedAuthorization: !_cancelled && _gainedAuthorization,
          cancelled: _cancelled,
          exitCode: exitCode,
        ),
      );
      unawaited(_eventsController.close());
    }
  }

  Future<void> dispose() async {
    await cancel();
    if (!_eventsController.isClosed) {
      await _eventsController.close();
    }
  }
}

class PolkitAgent {
  factory PolkitAgent({
    ArcaneBus? bus,
    PolkitService? service,
    PolkitAuthenticationHandler? handler,
    String locale = 'en_US.UTF-8',
    String objectPath = '/org/arcane/PolicyKit1/AuthenticationAgent',
  }) {
    final resolvedBus = bus ?? service?.bus ?? ArcaneBus();
    return PolkitAgent._(
      bus: resolvedBus,
      service: service ?? PolkitService(bus: resolvedBus),
      ownsService: service == null,
      handler: handler,
      locale: locale,
      objectPath: objectPath,
    );
  }

  PolkitAgent._({
    required ArcaneBus bus,
    required PolkitService service,
    required bool ownsService,
    required this.handler,
    required this.locale,
    required this.objectPath,
  })  : _bus = bus,
        _service = service,
        _ownsService = ownsService;

  final ArcaneBus _bus;
  final PolkitService _service;
  final bool _ownsService;
  final PolkitAuthenticationHandler? handler;
  final String locale;
  final String objectPath;
  late final _PolkitAgentObject _object = _PolkitAgentObject(this);
  final StreamController<PolkitAuthenticationRequest> _requestController =
      StreamController<PolkitAuthenticationRequest>.broadcast();
  final StreamController<String> _cancelController =
      StreamController<String>.broadcast();
  final StreamController<bool> _registeredController =
      StreamController<bool>.broadcast();
  final Map<String, Completer<DBusMethodResponse>> _pendingCalls = {};

  StreamSubscription<bool>? _availabilitySub;
  StreamSubscription<DBusSignal>? _conflictSub;
  PolkitSubject? _subject;
  bool _fallback = false;
  Map<String, DBusValue> _options = const {};
  bool _desiredActive = false;
  bool _registered = false;
  bool _objectExported = false;
  bool _recovering = false;

  PolkitService get service => _service;

  ArcaneBus get bus => _bus;

  bool get isRegistered => _registered;

  PolkitSubject? get subject => _subject;

  Stream<PolkitAuthenticationRequest> get onRequest =>
      _requestController.stream;

  Stream<String> get onCancel => _cancelController.stream;

  Stream<bool> get onRegisteredChanged => _registeredController.stream;

  bool get isAvailable => _registered;

  Future<void> start({
    PolkitSubject? subject,
    bool fallback = false,
    Map<String, DBusValue> options = const {},
  }) async {
    if (_registered) return;
    _desiredActive = true;
    _fallback = fallback;
    _options = Map<String, DBusValue>.unmodifiable(options);

    await _service.start();
    await _bus.requireSystemName(PolkitService.busName);
    final resolvedSubject = subject ??
        await PolkitSubject.currentSession(bus: _bus) ??
        await PolkitSubject.current();
    _subject = resolvedSubject;

    _availabilitySub ??= _service.onAvailabilityChanged.listen((present) {
      if (!_desiredActive) return;
      if (present && !_registered) {
        unawaited(_tryRecoverRegistration());
      } else if (!present && _registered) {
        _setRegistered(false);
      }
    });

    try {
      await _registerCurrent();
    } on ArcaneServiceConflictException {
      _startConflictWatch();
      rethrow;
    }
  }

  Future<bool> retryRegistration() async {
    if (!_desiredActive) return false;
    if (_registered) return true;
    await _service.start();
    if (!_service.isAvailable) return false;
    _subject ??= await PolkitSubject.currentSession(bus: _bus) ??
        await PolkitSubject.current();
    try {
      await _registerCurrent();
      return _registered;
    } on ArcaneServiceConflictException {
      _startConflictWatch();
      return false;
    }
  }

  void _setRegistered(bool value) {
    if (_registered == value) return;
    _registered = value;
    if (!_registeredController.isClosed) {
      _registeredController.add(value);
    }
  }

  void _startConflictWatch() {
    if (!_desiredActive || _registered || _conflictSub != null) return;
    _conflictSub = DBusSignalStream(
      _bus.system,
      sender: 'org.freedesktop.DBus',
      path: const DBusObjectPath.unchecked('/org/freedesktop/DBus'),
      interface: 'org.freedesktop.DBus',
      name: 'NameOwnerChanged',
    ).listen(
      (signal) {
        if (!_desiredActive || _registered) return;
        if (signal.values.length < 3) return;
        final name = stringValue(signal.values[0]) ?? '';
        final oldOwner = stringValue(signal.values[1]) ?? '';
        final newOwner = stringValue(signal.values[2]) ?? '';
        if (name.startsWith(':') && oldOwner.isNotEmpty && newOwner.isEmpty) {
          unawaited(_tryRecoverRegistration());
        }
      },
      onError: (_) {},
    );
  }

  Future<void> _stopConflictWatch() async {
    final sub = _conflictSub;
    _conflictSub = null;
    await sub?.cancel();
  }

  Future<void> _tryRecoverRegistration() async {
    if (_recovering ||
        !_desiredActive ||
        _registered ||
        !_service.isAvailable) {
      return;
    }
    _recovering = true;
    try {
      try {
        await _registerCurrent();
        return;
      } on ArcaneServiceConflictException {}
      await Future<void>.delayed(const Duration(milliseconds: 150));
      if (!_desiredActive || _registered || !_service.isAvailable) return;
      try {
        await _registerCurrent();
      } on ArcaneServiceConflictException {}
    } catch (_) {
    } finally {
      _recovering = false;
    }
  }

  Future<void> _registerCurrent() async {
    final targetSubject = _subject;
    if (targetSubject == null || _registered) return;
    if (!_objectExported) {
      await _bus.system.registerObject(_object);
      _objectExported = true;
    }
    try {
      if (_fallback || _options.isNotEmpty) {
        await _service.registerAuthenticationAgentWithOptions(
          subject: targetSubject,
          locale: locale,
          objectPath: objectPath,
          options: _options,
          fallback: _fallback,
        );
      } else {
        await _service.registerAuthenticationAgent(
          subject: targetSubject,
          locale: locale,
          objectPath: objectPath,
        );
      }
    } on DBusServiceUnknownException catch (error) {
      await _unregisterObject();
      throw ArcaneServiceUnavailableException(
        PolkitService.busName,
        interfaceName: PolkitService.authorityInterface,
        cause: error,
      );
    } on DBusMethodResponseException catch (error) {
      await _unregisterObject();
      throw ArcaneServiceConflictException(
        PolkitService.busName,
        interfaceName: PolkitService.agentInterface,
        message: 'Another polkit authentication agent is already registered '
            '(${error.errorName})',
        cause: error,
      );
    }
    _setRegistered(true);
    await _stopConflictWatch();
  }

  Future<void> _unregisterObject() async {
    if (!_objectExported) return;
    _objectExported = false;
    try {
      await _bus.system.unregisterObject(_object);
    } catch (_) {}
  }

  Future<void> stop() async {
    _desiredActive = false;
    await _availabilitySub?.cancel();
    _availabilitySub = null;
    await _stopConflictWatch();
    for (final cookie in _pendingCalls.keys.toList(growable: false)) {
      completeCancelled(cookie);
    }
    final wasRegistered = _registered;
    _setRegistered(false);
    final subject = _subject;
    _subject = null;
    if (wasRegistered && subject != null && _service.isAvailable) {
      try {
        await _service.unregisterAuthenticationAgent(
          subject: subject,
          objectPath: objectPath,
        );
      } on DBusMethodResponseException {}
    }
    await _unregisterObject();
    if (_ownsService) {
      await _service.stop();
    }
  }

  PolkitAgentHelperSession createHelperSession({
    required String username,
    required String cookie,
    String? locale,
  }) {
    return PolkitAgentHelperSession(
      username: username,
      cookie: cookie,
      locale: locale ?? this.locale,
    );
  }

  Future<List<String>> resolveUsernames(PolkitIdentity identity) async {
    if (identity.kind == 'unix-user') {
      final uid = identity.uid;
      if (uid == null) return const [];
      final users = await _readPasswdEntries();
      final match = users[uid];
      return match == null ? const [] : [match];
    }
    if (identity.kind == 'unix-group') {
      final gid = identity.gid;
      if (gid == null) return const [];
      return _readGroupMembers(gid);
    }
    return const [];
  }

  void completeSuccess(String cookie) {
    final completer = _pendingCalls.remove(cookie);
    if (completer != null && !completer.isCompleted) {
      completer.complete(DBusMethodSuccessResponse());
    }
  }

  void completeCancelled(
    String cookie, [
    String message = 'Authentication cancelled',
  ]) {
    final completer = _pendingCalls.remove(cookie);
    if (completer != null && !completer.isCompleted) {
      completer.complete(
        DBusMethodErrorResponse(
          PolkitService.errorCancelled,
          [DBusString(message)],
        ),
      );
    }
  }

  void completeFailed(
    String cookie, [
    String message = 'Authentication failed',
  ]) {
    final completer = _pendingCalls.remove(cookie);
    if (completer != null && !completer.isCompleted) {
      completer.complete(
        DBusMethodErrorResponse(
          PolkitService.errorFailed,
          [DBusString(message)],
        ),
      );
    }
  }

  Future<DBusMethodResponse> _handleBeginAuthentication(
    PolkitAuthenticationRequest request,
  ) {
    final completer = Completer<DBusMethodResponse>();
    final previous = _pendingCalls.remove(request.cookie);
    if (previous != null && !previous.isCompleted) {
      previous.complete(
        DBusMethodErrorResponse(
          PolkitService.errorCancelled,
          const [DBusString('Superseded authentication request')],
        ),
      );
    }
    _pendingCalls[request.cookie] = completer;

    if (!_requestController.isClosed) {
      _requestController.add(request);
    }

    final callback = handler;
    if (callback != null) {
      unawaited(
        Future<void>(() async {
          try {
            final identity = await callback(request);
            if (!completer.isCompleted) {
              if (identity != null) {
                completeSuccess(request.cookie);
              } else {
                completeCancelled(request.cookie);
              }
            }
          } catch (error) {
            if (!completer.isCompleted) {
              completeFailed(request.cookie, error.toString());
            }
          }
        }),
      );
    }

    return completer.future;
  }

  void _handleCancelAuthentication(String cookie) {
    if (!_cancelController.isClosed) {
      _cancelController.add(cookie);
    }
    completeCancelled(cookie);
  }

  Future<void> dispose() async {
    await stop();
    if (_ownsService) {
      await _service.dispose();
    }
    await _requestController.close();
    await _cancelController.close();
    await _registeredController.close();
  }
}

class _PolkitAgentObject extends DBusObject {
  _PolkitAgentObject(this._agent) : super(DBusObjectPath(_agent.objectPath));

  final PolkitAgent _agent;

  @override
  List<DBusIntrospectInterface> introspect() {
    return [
      DBusIntrospectInterface(
        PolkitService.agentInterface,
        methods: [
          DBusIntrospectMethod(
            'BeginAuthentication',
            args: [
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.in_,
                name: 'action_id',
              ),
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.in_,
                name: 'message',
              ),
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.in_,
                name: 'icon_name',
              ),
              DBusIntrospectArgument(
                DBusSignature('a{ss}'),
                DBusArgumentDirection.in_,
                name: 'details',
              ),
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.in_,
                name: 'cookie',
              ),
              DBusIntrospectArgument(
                DBusSignature('a(sa{sv})'),
                DBusArgumentDirection.in_,
                name: 'identities',
              ),
            ],
          ),
          DBusIntrospectMethod(
            'CancelAuthentication',
            args: [
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.in_,
                name: 'cookie',
              ),
            ],
          ),
        ],
      ),
    ];
  }

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    if (call.interface != PolkitService.agentInterface) {
      return DBusMethodErrorResponse.unknownInterface();
    }
    if (call.name == 'CancelAuthentication') {
      if (call.values.isEmpty) {
        return DBusMethodErrorResponse.invalidArgs();
      }
      final cookie = stringValue(call.values[0]) ?? '';
      _agent._handleCancelAuthentication(cookie);
      return DBusMethodSuccessResponse();
    }
    if (call.name != 'BeginAuthentication') {
      return DBusMethodErrorResponse.unknownMethod();
    }
    if (call.values.length < 6) {
      return DBusMethodErrorResponse.invalidArgs();
    }
    final identities = <PolkitIdentity>[];
    final identityValues = call.values[5];
    if (identityValues is DBusArray) {
      for (final entry in identityValues.children.whereType<DBusStruct>()) {
        identities.add(PolkitIdentity.fromDBus(entry));
      }
    }
    final request = PolkitAuthenticationRequest(
      actionId: stringValue(call.values[0]) ?? '',
      message: stringValue(call.values[1]) ?? '',
      iconName: stringValue(call.values[2]) ?? '',
      details: _readStringDict(call.values[3]),
      cookie: stringValue(call.values[4]) ?? '',
      identities: List.unmodifiable(identities),
    );
    return _agent._handleBeginAuthentication(request);
  }

  @override
  Future<DBusMethodResponse> getAllProperties(String interface) async {
    if (interface != PolkitService.agentInterface) {
      return DBusMethodErrorResponse.unknownInterface();
    }
    return DBusGetAllPropertiesResponse({});
  }
}

Map<String, String> _readStringDict(DBusValue? value) {
  final unwrapped = unwrapVariant(value);
  if (unwrapped is! DBusDict) return const {};
  return unwrapped.children.map(
    (key, child) => MapEntry(key.asString(), child.asString()),
  );
}

String _unescapeHelperText(String input) {
  if (!input.contains(r'\')) return input;
  final buffer = StringBuffer();
  var i = 0;
  while (i < input.length) {
    final ch = input[i];
    if (ch != r'\' || i + 1 >= input.length) {
      buffer.write(ch);
      i++;
      continue;
    }
    final next = input[i + 1];
    switch (next) {
      case 'n':
        buffer.write('\n');
        i += 2;
      case 'r':
        buffer.write('\r');
        i += 2;
      case 't':
        buffer.write('\t');
        i += 2;
      case 'b':
        buffer.write('\b');
        i += 2;
      case 'f':
        buffer.write('\f');
        i += 2;
      case r'\':
        buffer.write(r'\');
        i += 2;
      case '"':
        buffer.write('"');
        i += 2;
      default:
        if (i + 3 < input.length &&
            _isOctalDigit(input.codeUnitAt(i + 1)) &&
            _isOctalDigit(input.codeUnitAt(i + 2)) &&
            _isOctalDigit(input.codeUnitAt(i + 3))) {
          final code = int.parse(input.substring(i + 1, i + 4), radix: 8);
          buffer.writeCharCode(code);
          i += 4;
        } else {
          buffer.write(next);
          i += 2;
        }
    }
  }
  return buffer.toString();
}

bool _isOctalDigit(int unit) => unit >= 0x30 && unit <= 0x37;

Future<Map<int, String>> _readPasswdEntries() async {
  final result = <int, String>{};
  try {
    final content = await File('/etc/passwd').readAsString();
    for (final line in content.split('\n')) {
      if (line.isEmpty || line.startsWith('#')) continue;
      final parts = line.split(':');
      if (parts.length < 3) continue;
      final uid = int.tryParse(parts[2]);
      if (uid != null && parts[0].isNotEmpty) {
        result[uid] = parts[0];
      }
    }
  } catch (_) {}
  return result;
}

Future<List<String>> _readGroupMembers(int gid) async {
  final members = <String>{};
  try {
    final passwdContent = await File('/etc/passwd').readAsString();
    for (final line in passwdContent.split('\n')) {
      if (line.isEmpty || line.startsWith('#')) continue;
      final parts = line.split(':');
      if (parts.length < 4) continue;
      final primaryGid = int.tryParse(parts[3]);
      if (primaryGid == gid && parts[0].isNotEmpty) {
        members.add(parts[0]);
      }
    }
    final groupContent = await File('/etc/group').readAsString();
    for (final line in groupContent.split('\n')) {
      if (line.isEmpty || line.startsWith('#')) continue;
      final parts = line.split(':');
      if (parts.length < 4) continue;
      final entryGid = int.tryParse(parts[2]);
      if (entryGid == gid) {
        for (final name in parts[3].split(',')) {
          final trimmed = name.trim();
          if (trimmed.isNotEmpty) members.add(trimmed);
        }
      }
    }
  } catch (_) {}
  return List.unmodifiable(members);
}
