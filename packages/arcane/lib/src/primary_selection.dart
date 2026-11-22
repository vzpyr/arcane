import 'dart:async';
import 'dart:typed_data';

import 'bridge.dart';

class PrimarySelectionOffer {
  final int offerId;

  const PrimarySelectionOffer(this.offerId);

  Future<Uint8List?> receive(String mimeType) =>
      ShellBridge.instance.primarySelectionOfferReceive(offerId, mimeType);

  Future<void> destroy() =>
      ShellBridge.instance.primarySelectionOfferDestroy(offerId);

  Stream<String> get onOffer => ShellBridge.instance
      .onEventNamed('primarySelectionOffer.offer')
      .where((event) => (event.data?['offerId'] as num?)?.toInt() == offerId)
      .map((event) => event.data?['mimeType'] as String? ?? '');
}

class PrimarySelectionSource {
  final int sourceId;

  const PrimarySelectionSource(this.sourceId);

  Future<void> offer(String mimeType) =>
      ShellBridge.instance.primarySelectionSourceOffer(sourceId, mimeType);

  Future<void> setData(String mimeType, Uint8List bytes) =>
      ShellBridge.instance.primarySelectionSourceSetData(
        sourceId,
        mimeType,
        bytes,
      );

  Future<void> destroy() =>
      ShellBridge.instance.primarySelectionSourceDestroy(sourceId);

  Stream<String> get onSend => ShellBridge.instance
      .onEventNamed('primarySelectionSource.send')
      .where((event) => (event.data?['sourceId'] as num?)?.toInt() == sourceId)
      .map((event) => event.data?['mimeType'] as String? ?? '');

  Stream<void> get onCancelled => ShellBridge.instance
      .onEventNamed('primarySelectionSource.cancelled')
      .where((event) => (event.data?['sourceId'] as num?)?.toInt() == sourceId)
      .map((_) {});
}

class PrimarySelectionOfferInfo {
  final int offerId;
  final List<String> mimeTypes;

  const PrimarySelectionOfferInfo({
    required this.offerId,
    this.mimeTypes = const [],
  });

  factory PrimarySelectionOfferInfo.fromMap(Map<dynamic, dynamic> map) {
    final raw = map['mimeTypes'] as List? ?? const [];
    return PrimarySelectionOfferInfo(
      offerId: (map['offerId'] as num?)?.toInt() ?? 0,
      mimeTypes: raw.map((value) => value.toString()).toList(),
    );
  }
}

class PrimarySelection {
  static final PrimarySelection instance = PrimarySelection._();

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  void _track(StreamSubscription<dynamic> subscription) {
    _subscriptions.add(subscription);
  }

  final Map<int, PrimarySelectionOfferInfo> _offers = {};
  final StreamController<int> _dataOfferController =
      StreamController<int>.broadcast();
  final StreamController<int?> _selectionController =
      StreamController<int?>.broadcast();
  final StreamController<Map<String, dynamic>> _offerController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _sourceSendController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _sourceCancelledController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<void> _finishedController =
      StreamController<void>.broadcast();

  bool _supported = false;
  int _version = 0;
  bool _deviceCreated = false;
  int? _currentOfferId;
  bool _initialized = false;

  PrimarySelection._() {
    _track(ShellBridge.instance
        .onEventNamed('primarySelection.dataOffer')
        .listen((event) {
      final offerId = (event.data?['offerId'] as num?)?.toInt() ?? 0;
      _offers.putIfAbsent(
        offerId,
        () => PrimarySelectionOfferInfo(offerId: offerId),
      );
      _dataOfferController.add(offerId);
    }));

    _track(ShellBridge.instance
        .onEventNamed('primarySelection.selection')
        .listen((event) {
      final offerId = (event.data?['offerId'] as num?)?.toInt();
      _currentOfferId = offerId;
      _selectionController.add(offerId);
    }));

    _track(ShellBridge.instance
        .onEventNamed('primarySelectionOffer.offer')
        .listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      final offerId = (data['offerId'] as num?)?.toInt() ?? 0;
      final mimeType = data['mimeType'] as String? ?? '';
      final current = _offers[offerId];
      _offers[offerId] = PrimarySelectionOfferInfo(
        offerId: offerId,
        mimeTypes: current == null || current.mimeTypes.contains(mimeType)
            ? (current?.mimeTypes ?? const [])
            : [...current.mimeTypes, mimeType],
      );
      _offerController.add(Map<String, dynamic>.from(data));
    }));

    _track(ShellBridge.instance
        .onEventNamed('primarySelectionSource.send')
        .listen((event) {
      _sourceSendController
          .add(Map<String, dynamic>.from(event.data ?? const {}));
    }));

    _track(ShellBridge.instance
        .onEventNamed('primarySelectionSource.cancelled')
        .listen((event) {
      _sourceCancelledController
          .add(Map<String, dynamic>.from(event.data ?? const {}));
    }));

    unawaited(refresh());
  }

  bool get supported => _supported;
  int get version => _version;
  bool get deviceCreated => _deviceCreated;
  int? get currentOfferId => _currentOfferId;
  bool get isInitialized => _initialized;
  List<PrimarySelectionOfferInfo> get offers =>
      List.unmodifiable(_offers.values);
  PrimarySelectionOffer? get currentOffer {
    final offerId = _currentOfferId;
    if (offerId == null) return null;
    return PrimarySelectionOffer(offerId);
  }

  Stream<int> get onDataOffer => _dataOfferController.stream;
  Stream<int?> get onSelection => _selectionController.stream;
  Stream<Map<String, dynamic>> get onOffer => _offerController.stream;
  Stream<Map<String, dynamic>> get onSourceSend => _sourceSendController.stream;
  Stream<Map<String, dynamic>> get onSourceCancelled =>
      _sourceCancelledController.stream;
  Stream<void> get onFinished => _finishedController.stream;

  Future<void> refresh() async {
    final info = await ShellBridge.instance.primarySelectionGetInfo();
    _supported = info['supported'] as bool? ?? false;
    _version = (info['version'] as num?)?.toInt() ?? 0;
    _deviceCreated = info['deviceCreated'] as bool? ?? false;
    _currentOfferId = (info['currentOfferId'] as num?)?.toInt();
    final raw = info['offers'] as List? ?? const [];
    _offers
      ..clear()
      ..addEntries(raw
          .whereType<Map>()
          .map(PrimarySelectionOfferInfo.fromMap)
          .map((offer) => MapEntry(offer.offerId, offer)));
    _initialized = true;
  }

  Future<void> getDevice() async {
    await ShellBridge.instance.primarySelectionGetDevice();
    _deviceCreated = true;
  }

  Future<void> destroyDevice() async {
    await ShellBridge.instance.primarySelectionDestroyDevice();
    _deviceCreated = false;
    _currentOfferId = null;
    _offers.clear();
  }

  Future<void> destroyManager() async {
    await ShellBridge.instance.primarySelectionDestroyManager();
    _supported = false;
    _deviceCreated = false;
    _currentOfferId = null;
    _offers.clear();
  }

  Future<PrimarySelectionSource?> createSource() async {
    if (!_initialized) {
      await refresh();
    }
    if (!_supported) return null;
    final id = await ShellBridge.instance.primarySelectionCreateSource();
    if (id == 0) return null;
    return PrimarySelectionSource(id);
  }

  Future<void> setSelection(int? sourceId, {required int serial}) async {
    await ShellBridge.instance
        .primarySelectionSetSelection(sourceId, serial: serial);
  }

  PrimarySelectionOffer? offer(int offerId) {
    if (!_offers.containsKey(offerId)) return null;
    return PrimarySelectionOffer(offerId);
  }

  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await _dataOfferController.close();
    await _selectionController.close();
    await _offerController.close();
    await _sourceSendController.close();
    await _sourceCancelledController.close();
    await _finishedController.close();
  }
}
