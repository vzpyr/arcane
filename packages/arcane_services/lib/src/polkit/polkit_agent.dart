import 'dart:async';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/arcane_exceptions.dart';
import '../core/dbus_values.dart';
import 'polkit_service.dart';

typedef PolkitAuthenticationHandler = Future<PolkitIdentity?> Function(
  PolkitAuthenticationRequest request,
);

class PolkitAgent {
  factory PolkitAgent({
    ArcaneBus? bus,
    PolkitService? service,
    PolkitAuthenticationHandler? handler,
    String locale = 'en_US.UTF-8',
    String objectPath = '/org/arcane/PolicyKit1/AuthenticationAgent',
  }) {
    final resolvedBus = bus ?? ArcaneBus();
    return PolkitAgent._(
      bus: resolvedBus,
      service: service ?? PolkitService(bus: resolvedBus),
      handler: handler,
      locale: locale,
      objectPath: objectPath,
    );
  }

  PolkitAgent._({
    required ArcaneBus bus,
    required PolkitService service,
    required this.handler,
    required this.locale,
    required this.objectPath,
  })  : _bus = bus,
        _service = service;

  final ArcaneBus _bus;
  final PolkitService _service;
  final PolkitAuthenticationHandler? handler;
  final String locale;
  final String objectPath;
  late final _PolkitAgentObject _object = _PolkitAgentObject(this);
  final StreamController<PolkitAuthenticationRequest> _requestController =
      StreamController<PolkitAuthenticationRequest>.broadcast();

  PolkitSubject? _subject;
  bool _registered = false;

  bool get isRegistered => _registered;

  PolkitSubject? get subject => _subject;

  Stream<PolkitAuthenticationRequest> get onRequest =>
      _requestController.stream;

  bool get isAvailable => _registered;

  Future<void> start({PolkitSubject? subject}) async {
    if (_registered) return;
    await _bus.requireSystemName(PolkitService.busName);
    final resolvedSubject = subject ??
        await PolkitSubject.currentSession() ??
        await PolkitSubject.current();
    await _bus.system.registerObject(_object);
    try {
      await _service.registerAuthenticationAgent(
        subject: resolvedSubject,
        locale: locale,
        objectPath: objectPath,
      );
    } on DBusServiceUnknownException catch (error) {
      await _bus.system.unregisterObject(_object);
      throw ArcaneServiceUnavailableException(
        PolkitService.busName,
        interfaceName: PolkitService.authorityInterface,
        cause: error,
      );
    } on DBusMethodResponseException catch (error) {
      await _bus.system.unregisterObject(_object);
      throw ArcaneServiceConflictException(
        PolkitService.busName,
        interfaceName: PolkitService.agentInterface,
        message: 'Another polkit authentication agent is already registered '
            '(${error.errorName})',
        cause: error,
      );
    }
    _subject = resolvedSubject;
    _registered = true;
  }

  Future<void> stop() async {
    if (!_registered) return;
    _registered = false;
    final subject = _subject;
    _subject = null;
    if (subject != null) {
      try {
        await _service.unregisterAuthenticationAgent(
          subject: subject,
          objectPath: objectPath,
        );
      } on DBusMethodResponseException {}
    }
    await _bus.system.unregisterObject(_object);
  }

  Future<void> respond(
    PolkitAuthenticationRequest request,
    PolkitIdentity? identity,
  ) async {
    if (identity == null) return;
    await _service.authenticationAgentResponse(
      cookie: request.cookie,
      identity: identity,
    );
  }

  Future<void> _handleRequest(PolkitAuthenticationRequest request) async {
    if (!_requestController.isClosed) {
      _requestController.add(request);
    }
    final callback = handler;
    if (callback == null) return;
    try {
      final identity = await callback(request);
      await respond(request, identity);
    } catch (_) {}
  }

  Future<void> dispose() async {
    await stop();
    await _requestController.close();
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
        ],
      ),
    ];
  }

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    if (call.interface != PolkitService.agentInterface) {
      return DBusMethodErrorResponse.unknownInterface();
    }
    if (call.name != 'BeginAuthentication') {
      return DBusMethodErrorResponse.unknownMethod();
    }
    final identities = <PolkitIdentity>[];
    final identityValues = call.values.length > 5 ? call.values[5] : null;
    if (identityValues is DBusArray) {
      for (final entry in identityValues.children.whereType<DBusStruct>()) {
        identities.add(PolkitIdentity.fromDBus(entry));
      }
    }
    final request = PolkitAuthenticationRequest(
      actionId: call.values[0].asString(),
      message: call.values[1].asString(),
      iconName: call.values[2].asString(),
      details: _readStringDict(call.values[3]),
      cookie: call.values[4].asString(),
      identities: identities,
    );
    unawaited(_agent._handleRequest(request));
    return DBusMethodSuccessResponse();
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
