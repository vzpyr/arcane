import 'dart:async';
import 'dart:convert';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/dbus_values.dart';

class NetworkdAddress {
  final int family;
  final String address;
  final String? peer;
  final int prefixLength;
  final int scope;
  final String scopeString;
  final int flags;
  final String flagsString;
  final String label;
  final String configSource;
  final String configState;
  final int? preferredLifetimeUSec;
  final int? validLifetimeUSec;

  const NetworkdAddress({
    required this.family,
    required this.address,
    required this.peer,
    required this.prefixLength,
    required this.scope,
    required this.scopeString,
    required this.flags,
    required this.flagsString,
    required this.label,
    required this.configSource,
    required this.configState,
    required this.preferredLifetimeUSec,
    required this.validLifetimeUSec,
  });

  bool get isIpv6 => family == 10;

  factory NetworkdAddress.fromJson(Map<String, Object?> json) {
    return NetworkdAddress(
      family: nativeInt(json['Family']) ?? 0,
      address: nativeString(json['Address']) ?? '',
      peer: nativeString(json['Peer']),
      prefixLength: nativeInt(json['PrefixLength']) ?? 0,
      scope: nativeInt(json['Scope']) ?? 0,
      scopeString: nativeString(json['ScopeString']) ?? '',
      flags: nativeInt(json['Flags']) ?? 0,
      flagsString: nativeString(json['FlagsString']) ?? '',
      label: nativeString(json['Label']) ?? '',
      configSource: nativeString(json['ConfigSource']) ?? '',
      configState: nativeString(json['ConfigState']) ?? '',
      preferredLifetimeUSec: nativeInt(
          json['PreferredLifetimeUSec'] ?? json['PreferredLifetimeUsec']),
      validLifetimeUSec:
          nativeInt(json['ValidLifetimeUSec'] ?? json['ValidLifetimeUsec']),
    );
  }
}

class NetworkdLink {
  NetworkdLink._({
    required ArcaneBus bus,
    required this.path,
    required this.ifIndex,
    required this.name,
    required this.flags,
    required this.operationalState,
    required this.carrierState,
    required this.addressState,
    required this.ipv4AddressState,
    required this.ipv6AddressState,
    required this.onlineState,
    required this.administrativeState,
    required this.setupState,
    required this.bitRateRx,
    required this.bitRateTx,
    required this.addresses,
    required this.rawProperties,
    required this.rawJson,
  }) : _bus = bus;

  static const interfaceName = 'org.freedesktop.network1.Link';

  final ArcaneBus _bus;
  final String path;
  final int ifIndex;
  final String name;
  final int flags;
  final String operationalState;
  final String carrierState;
  final String addressState;
  final String ipv4AddressState;
  final String ipv6AddressState;
  final String onlineState;
  final String administrativeState;
  final String setupState;
  final int? bitRateRx;
  final int? bitRateTx;
  final List<NetworkdAddress> addresses;
  final Map<String, Object?> rawProperties;
  final Map<String, Object?> rawJson;

  String get objectPath => path;

  bool get isUp =>
      operationalState == 'routable' || operationalState == 'degraded';

  bool get hasCarrier => carrierState == 'carrier';

  bool get isConfigured => setupState == 'configured';

  List<NetworkdAddress> get ipv4Addresses =>
      addresses.where((item) => !item.isIpv6).toList();

  List<NetworkdAddress> get ipv6Addresses =>
      addresses.where((item) => item.isIpv6).toList();

  late final DBusRemoteObject rawObject = DBusRemoteObject(
    _bus.system,
    name: NetworkdService.busName,
    path: DBusObjectPath(path),
  );

  late final Stream<DBusPropertiesChangedSignal> _properties =
      rawObject.propertiesChanged;

  Stream<DBusPropertiesChangedSignal> get onPropertiesChanged => _properties
      .where((signal) => signal.propertiesInterface == interfaceName);

  Future<String> describe() async {
    final reply = await rawObject.callMethod(
      interfaceName,
      'Describe',
      const [],
      replySignature: DBusSignature('s'),
    );
    return reply.returnValues.isEmpty
        ? ''
        : stringValue(reply.returnValues.first) ?? '';
  }

  Future<void> renew() =>
      rawObject.callMethod(interfaceName, 'Renew', const []);

  Future<void> forceRenew() =>
      rawObject.callMethod(interfaceName, 'ForceRenew', const []);

  Future<void> reconfigure() =>
      rawObject.callMethod(interfaceName, 'Reconfigure', const []);

  Future<void> revertNTP() =>
      rawObject.callMethod(interfaceName, 'RevertNTP', const []);

  Future<void> revertDNS() =>
      rawObject.callMethod(interfaceName, 'RevertDNS', const []);

  Future<void> setNTP(List<String> servers) => rawObject.callMethod(
        interfaceName,
        'SetNTP',
        [DBusArray.string(servers)],
      );

  Future<void> setDomains(List<NetworkdDomain> domains) => rawObject.callMethod(
        interfaceName,
        'SetDomains',
        [
          DBusArray(
            DBusSignature('(sb)'),
            domains.map(
              (domain) => DBusStruct([
                DBusString(domain.domain),
                DBusBoolean(domain.routeOnly),
              ]),
            ),
          ),
        ],
      );

  Future<void> setDefaultRoute(bool enabled) => rawObject.callMethod(
        interfaceName,
        'SetDefaultRoute',
        [DBusBoolean(enabled)],
      );

  Future<void> setLLMNR(String mode) => rawObject.callMethod(
        interfaceName,
        'SetLLMNR',
        [DBusString(mode)],
      );

  Future<void> setMulticastDNS(String mode) => rawObject.callMethod(
        interfaceName,
        'SetMulticastDNS',
        [DBusString(mode)],
      );

  Future<void> setDNSOverTLS(String mode) => rawObject.callMethod(
        interfaceName,
        'SetDNSOverTLS',
        [DBusString(mode)],
      );

  Future<void> setDNSSEC(String mode) => rawObject.callMethod(
        interfaceName,
        'SetDNSSEC',
        [DBusString(mode)],
      );

  Future<void> setDNSSECNegativeTrustAnchors(List<String> names) =>
      rawObject.callMethod(
        interfaceName,
        'SetDNSSECNegativeTrustAnchors',
        [DBusArray.string(names)],
      );
}

class NetworkdDomain {
  final String domain;
  final bool routeOnly;

  const NetworkdDomain({required this.domain, this.routeOnly = false});
}

class NetworkdSnapshot {
  final String operationalState;
  final String carrierState;
  final String addressState;
  final String ipv4AddressState;
  final String ipv6AddressState;
  final String onlineState;
  final int namespaceId;
  final int namespaceNsid;
  final List<NetworkdLink> links;

  const NetworkdSnapshot({
    required this.operationalState,
    required this.carrierState,
    required this.addressState,
    required this.ipv4AddressState,
    required this.ipv6AddressState,
    required this.onlineState,
    required this.namespaceId,
    required this.namespaceNsid,
    required this.links,
  });

  const NetworkdSnapshot.empty()
      : operationalState = '',
        carrierState = '',
        addressState = '',
        ipv4AddressState = '',
        ipv6AddressState = '',
        onlineState = '',
        namespaceId = 0,
        namespaceNsid = 0,
        links = const [];
}

class NetworkdService {
  NetworkdService({ArcaneBus? bus}) : _bus = bus ?? ArcaneBus();

  static const busName = 'org.freedesktop.network1';
  static const managerInterfaceName = 'org.freedesktop.network1.Manager';
  static const linkInterfaceName = NetworkdLink.interfaceName;
  static const _managerPath =
      DBusObjectPath.unchecked('/org/freedesktop/network1');

  final ArcaneBus _bus;
  final StreamController<NetworkdSnapshot> _snapshotController =
      StreamController<NetworkdSnapshot>.broadcast();
  final StreamController<NetworkdLink> _linkAddedController =
      StreamController<NetworkdLink>.broadcast();
  final StreamController<NetworkdLink> _linkRemovedController =
      StreamController<NetworkdLink>.broadcast();

  late final DBusRemoteObject _manager = DBusRemoteObject(
    _bus.system,
    name: busName,
    path: _managerPath,
  );

  StreamSubscription<DBusPropertiesChangedSignal>? _managerSubscription;
  StreamSubscription<DBusSignal>? _signalSubscription;
  final Map<String, StreamSubscription<DBusPropertiesChangedSignal>>
      _linkSubscriptions = {};
  NetworkdSnapshot _snapshot = const NetworkdSnapshot.empty();
  bool _started = false;
  bool _refreshing = false;
  bool _refreshQueued = false;

  NetworkdSnapshot get snapshot => _snapshot;

  List<NetworkdLink> get links => _snapshot.links;

  String get operationalState => _snapshot.operationalState;

  String get carrierState => _snapshot.carrierState;

  String get addressState => _snapshot.addressState;

  String get onlineState => _snapshot.onlineState;

  String get objectPath => _managerPath.value;

  DBusRemoteObject get rawObject => _manager;

  Stream<NetworkdSnapshot> get onChanged => _snapshotController.stream;

  Stream<NetworkdLink> get onLinkAdded => _linkAddedController.stream;

  Stream<NetworkdLink> get onLinkRemoved => _linkRemovedController.stream;

  Future<bool> get isAvailable => _bus.hasSystemName(busName);

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _managerSubscription = _manager.propertiesChanged.listen(
      (signal) {
        if (signal.propertiesInterface == managerInterfaceName) {
          unawaited(_scheduleRefresh());
        }
      },
      onError: (Object error) {},
    );
    _signalSubscription = DBusSignalStream(
      _bus.system,
      sender: busName,
      path: _managerPath,
      interface: managerInterfaceName,
    ).listen(
      (signal) {
        if (signal.name == 'LinkAdded' || signal.name == 'LinkRemoved') {
          unawaited(_scheduleRefresh());
        }
      },
      onError: (Object error) {},
    );
    await refresh();
  }

  Future<void> refresh() async {
    if (_refreshing) {
      _refreshQueued = true;
      return;
    }
    _refreshing = true;
    try {
      do {
        _refreshQueued = false;
        await _load();
      } while (_refreshQueued);
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _load() async {
    var managerProperties = <String, DBusValue>{};
    try {
      managerProperties = await _manager.getAllProperties(managerInterfaceName);
    } on Exception {}
    final links = <NetworkdLink>[];
    try {
      final reply = await _manager.callMethod(
        managerInterfaceName,
        'ListLinks',
        const [],
        replySignature: DBusSignature('a(iso)'),
      );
      final value =
          reply.returnValues.isEmpty ? null : reply.returnValues.first;
      if (value is DBusArray) {
        for (final child in value.children) {
          if (child is! DBusStruct || child.children.length < 3) continue;
          final ifIndex = intValue(child.children[0]) ?? 0;
          final name = stringValue(child.children[1]) ?? '';
          final path = objectPathValue(child.children[2]) ?? '';
          final link = await _readLink(ifIndex, name, path);
          if (link != null) links.add(link);
        }
      }
    } on Exception {
      links.clear();
    }
    links.sort((a, b) => a.ifIndex.compareTo(b.ifIndex));
    final previous = _snapshot.links;
    _snapshot = NetworkdSnapshot(
      operationalState:
          stringValue(managerProperties['OperationalState']) ?? '',
      carrierState: stringValue(managerProperties['CarrierState']) ?? '',
      addressState: stringValue(managerProperties['AddressState']) ?? '',
      ipv4AddressState:
          stringValue(managerProperties['IPv4AddressState']) ?? '',
      ipv6AddressState:
          stringValue(managerProperties['IPv6AddressState']) ?? '',
      onlineState: stringValue(managerProperties['OnlineState']) ?? '',
      namespaceId: intValue(managerProperties['NamespaceId']) ?? 0,
      namespaceNsid: intValue(managerProperties['NamespaceNSID']) ?? 0,
      links: List.unmodifiable(links),
    );
    await _syncLinkSubscriptions(links);
    if (!_snapshotController.isClosed) _snapshotController.add(_snapshot);
    for (final link in links) {
      if (!previous.any((item) => item.path == link.path)) {
        if (!_linkAddedController.isClosed) _linkAddedController.add(link);
      }
    }
    for (final link in previous) {
      if (!links.any((item) => item.path == link.path)) {
        if (!_linkRemovedController.isClosed) _linkRemovedController.add(link);
      }
    }
  }

  Future<NetworkdLink?> _readLink(
    int ifIndex,
    String name,
    String path,
  ) async {
    if (path.isEmpty) return null;
    var properties = <String, DBusValue>{};
    try {
      properties = await DBusRemoteObject(
        _bus.system,
        name: busName,
        path: DBusObjectPath(path),
      ).getAllProperties(linkInterfaceName);
    } on Exception {}
    var json = <String, Object?>{};
    try {
      final reply = await _manager.callMethod(
        managerInterfaceName,
        'DescribeLink',
        [DBusInt32(ifIndex)],
        replySignature: DBusSignature('s'),
      );
      final text = reply.returnValues.isEmpty
          ? ''
          : stringValue(reply.returnValues.first) ?? '';
      if (text.isNotEmpty) {
        final decoded = jsonDecode(text);
        if (decoded is Map) {
          json = decoded.map((key, value) => MapEntry('$key', value));
        }
      }
    } on Exception {}
    final nativeProperties = nativeMap(properties);
    final addresses = <NetworkdAddress>[];
    final rawAddresses = json['Addresses'];
    if (rawAddresses is List) {
      for (final item in rawAddresses) {
        if (item is Map) {
          addresses.add(
            NetworkdAddress.fromJson(
              item.map((key, value) => MapEntry('$key', value)),
            ),
          );
        }
      }
    }
    final bitRates = nativeProperties['BitRates'];
    int? bitRateRx;
    int? bitRateTx;
    if (bitRates is List && bitRates.length >= 2) {
      bitRateRx = nativeInt(bitRates[0]);
      bitRateTx = nativeInt(bitRates[1]);
    }
    return NetworkdLink._(
      bus: _bus,
      path: path,
      ifIndex: ifIndex,
      name: name,
      flags: nativeInt(nativeProperties['Flags']) ?? 0,
      operationalState:
          nativeString(nativeProperties['OperationalState']) ?? '',
      carrierState: nativeString(nativeProperties['CarrierState']) ?? '',
      addressState: nativeString(nativeProperties['AddressState']) ?? '',
      ipv4AddressState:
          nativeString(nativeProperties['IPv4AddressState']) ?? '',
      ipv6AddressState:
          nativeString(nativeProperties['IPv6AddressState']) ?? '',
      onlineState: nativeString(nativeProperties['OnlineState']) ?? '',
      administrativeState:
          nativeString(nativeProperties['AdministrativeState']) ?? '',
      setupState: nativeString(json['SetupState']) ??
          nativeString(nativeProperties['AdministrativeState']) ??
          '',
      bitRateRx: bitRateRx,
      bitRateTx: bitRateTx,
      addresses: List.unmodifiable(addresses),
      rawProperties: nativeProperties,
      rawJson: json,
    );
  }

  Future<void> _syncLinkSubscriptions(List<NetworkdLink> links) async {
    final paths = {for (final link in links) link.path};
    for (final entry in _linkSubscriptions.entries.toList()) {
      if (!paths.contains(entry.key)) {
        await entry.value.cancel();
        _linkSubscriptions.remove(entry.key);
      }
    }
    for (final link in links) {
      if (_linkSubscriptions.containsKey(link.path)) continue;
      _linkSubscriptions[link.path] = link.rawObject.propertiesChanged.listen(
        (signal) {
          if (signal.propertiesInterface == linkInterfaceName) {
            unawaited(_scheduleRefresh());
          }
        },
        onError: (Object error) {},
      );
    }
  }

  Future<void> _scheduleRefresh() async {
    if (!_started) return;
    await refresh();
  }

  Future<String> describe() async {
    final reply = await _manager.callMethod(
      managerInterfaceName,
      'Describe',
      const [],
      replySignature: DBusSignature('s'),
    );
    return reply.returnValues.isEmpty
        ? ''
        : stringValue(reply.returnValues.first) ?? '';
  }

  Future<void> reload() =>
      _manager.callMethod(managerInterfaceName, 'Reload', const []);

  NetworkdLink? linkByName(String name) {
    for (final link in _snapshot.links) {
      if (link.name == name) return link;
    }
    return null;
  }

  NetworkdLink? linkByIndex(int ifIndex) {
    for (final link in _snapshot.links) {
      if (link.ifIndex == ifIndex) return link;
    }
    return null;
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    await _managerSubscription?.cancel();
    _managerSubscription = null;
    await _signalSubscription?.cancel();
    _signalSubscription = null;
    for (final subscription in _linkSubscriptions.values) {
      await subscription.cancel();
    }
    _linkSubscriptions.clear();
  }

  Future<void> dispose() async {
    await stop();
    await _snapshotController.close();
    await _linkAddedController.close();
    await _linkRemovedController.close();
  }
}

class NetworkdException implements Exception {
  final String message;

  const NetworkdException(this.message);

  @override
  String toString() => 'NetworkdException: $message';
}
