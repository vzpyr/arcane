import 'dart:async';
import 'dart:typed_data';

import 'bridge.dart';

class ExtDataControlSource {
  final int sourceId;

  const ExtDataControlSource(this.sourceId);

  Future<void> offer(String mimeType) =>
      ShellBridge.instance.extDataControlSourceOffer(sourceId, mimeType);

  Future<void> setData(String mimeType, Uint8List bytes) =>
      ShellBridge.instance.extDataControlSourceSetData(
        sourceId,
        mimeType,
        bytes,
      );

  Future<void> destroy() =>
      ShellBridge.instance.extDataControlSourceDestroy(sourceId);

  Stream<String> get onSend => ShellBridge.instance
      .onEventNamed('extDataControlSource.send')
      .where((event) => (event.data?['sourceId'] as num?)?.toInt() == sourceId)
      .map((event) => event.data?['mimeType'] as String? ?? '');

  Stream<void> get onCancelled => ShellBridge.instance
      .onEventNamed('extDataControlSource.cancelled')
      .where((event) => (event.data?['sourceId'] as num?)?.toInt() == sourceId)
      .map((_) {});
}

class ExtDataControlOffer {
  final int offerId;

  const ExtDataControlOffer(this.offerId);

  Future<Uint8List?> receive(String mimeType) =>
      ShellBridge.instance.extDataControlOfferReceive(offerId, mimeType);

  Future<void> destroy() =>
      ShellBridge.instance.extDataControlOfferDestroy(offerId);

  Stream<String> get onOffer => ShellBridge.instance
      .onEventNamed('extDataControlOffer.offer')
      .where((event) => (event.data?['offerId'] as num?)?.toInt() == offerId)
      .map((event) => event.data?['mimeType'] as String? ?? '');
}

class ExtDataControlOfferInfo {
  final int offerId;
  final List<String> mimeTypes;

  const ExtDataControlOfferInfo({
    required this.offerId,
    this.mimeTypes = const [],
  });

  factory ExtDataControlOfferInfo.fromMap(Map<dynamic, dynamic> map) {
    final raw = map['mimeTypes'] as List? ?? const [];
    return ExtDataControlOfferInfo(
      offerId: (map['offerId'] as num?)?.toInt() ?? 0,
      mimeTypes: raw.map((value) => value.toString()).toList(),
    );
  }
}

class ExtDataControl {
  static final ExtDataControl instance = ExtDataControl._();

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  void _track(StreamSubscription<dynamic> subscription) {
    _subscriptions.add(subscription);
  }

  final Map<int, ExtDataControlOfferInfo> _offers = {};
  final StreamController<int> _dataOfferController =
      StreamController<int>.broadcast();
  final StreamController<int?> _selectionController =
      StreamController<int?>.broadcast();
  final StreamController<int?> _primarySelectionController =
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
  int? _primaryOfferId;
  bool _initialized = false;

  ExtDataControl._() {
    _track(ShellBridge.instance
        .onEventNamed('extDataControl.dataOffer')
        .listen((event) {
      final offerId = (event.data?['offerId'] as num?)?.toInt() ?? 0;
      _offers.putIfAbsent(
        offerId,
        () => ExtDataControlOfferInfo(offerId: offerId),
      );
      _dataOfferController.add(offerId);
    }));

    _track(ShellBridge.instance
        .onEventNamed('extDataControl.selection')
        .listen((event) {
      final offerId = (event.data?['offerId'] as num?)?.toInt();
      _currentOfferId = offerId;
      _selectionController.add(offerId);
    }));

    _track(ShellBridge.instance
        .onEventNamed('extDataControl.primarySelection')
        .listen((event) {
      final offerId = (event.data?['offerId'] as num?)?.toInt();
      _primaryOfferId = offerId;
      _primarySelectionController.add(offerId);
    }));

    _track(ShellBridge.instance
        .onEventNamed('extDataControlOffer.offer')
        .listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      final offerId = (data['offerId'] as num?)?.toInt() ?? 0;
      final mimeType = data['mimeType'] as String? ?? '';
      final current = _offers[offerId];
      _offers[offerId] = ExtDataControlOfferInfo(
        offerId: offerId,
        mimeTypes: current == null || current.mimeTypes.contains(mimeType)
            ? (current?.mimeTypes ?? const [])
            : [...current.mimeTypes, mimeType],
      );
      _offerController.add(Map<String, dynamic>.from(data));
    }));

    _track(ShellBridge.instance
        .onEventNamed('extDataControlSource.send')
        .listen((event) {
      _sourceSendController
          .add(Map<String, dynamic>.from(event.data ?? const {}));
    }));

    _track(ShellBridge.instance
        .onEventNamed('extDataControlSource.cancelled')
        .listen((event) {
      _sourceCancelledController
          .add(Map<String, dynamic>.from(event.data ?? const {}));
    }));

    _track(ShellBridge.instance
        .onEventNamed('extDataControl.finished')
        .listen((_) {
      _currentOfferId = null;
      _primaryOfferId = null;
      _offers.clear();
      _deviceCreated = false;
      _finishedController.add(null);
    }));

    unawaited(refresh());
  }

  bool get supported => _supported;
  int get version => _version;
  bool get deviceCreated => _deviceCreated;
  int? get currentOfferId => _currentOfferId;
  int? get primaryOfferId => _primaryOfferId;
  bool get isInitialized => _initialized;
  List<ExtDataControlOfferInfo> get offers => List.unmodifiable(_offers.values);

  Stream<int> get onDataOffer => _dataOfferController.stream;
  Stream<int?> get onSelection => _selectionController.stream;
  Stream<int?> get onPrimarySelection => _primarySelectionController.stream;
  Stream<Map<String, dynamic>> get onOffer => _offerController.stream;
  Stream<Map<String, dynamic>> get onSourceSend => _sourceSendController.stream;
  Stream<Map<String, dynamic>> get onSourceCancelled =>
      _sourceCancelledController.stream;
  Stream<void> get onFinished => _finishedController.stream;

  Future<void> refresh() async {
    final info = await ShellBridge.instance.extDataControlGetInfo();
    _supported = info['supported'] as bool? ?? false;
    _version = (info['version'] as num?)?.toInt() ?? 0;
    _deviceCreated = info['deviceCreated'] as bool? ?? false;
    _currentOfferId = (info['currentOfferId'] as num?)?.toInt();
    _primaryOfferId = (info['primaryOfferId'] as num?)?.toInt();
    final raw = info['offers'] as List? ?? const [];
    _offers
      ..clear()
      ..addEntries(raw
          .whereType<Map>()
          .map(ExtDataControlOfferInfo.fromMap)
          .map((offer) => MapEntry(offer.offerId, offer)));
    _initialized = true;
  }

  Future<void> getDevice() async {
    await ShellBridge.instance.extDataControlGetDevice();
    _deviceCreated = true;
  }

  Future<void> destroyDevice() async {
    await ShellBridge.instance.extDataControlDestroyDevice();
    _deviceCreated = false;
    _currentOfferId = null;
    _primaryOfferId = null;
    _offers.clear();
  }

  Future<void> destroyManager() async {
    await ShellBridge.instance.extDataControlDestroyManager();
    _supported = false;
    _deviceCreated = false;
    _currentOfferId = null;
    _primaryOfferId = null;
    _offers.clear();
  }

  Future<ExtDataControlSource?> createSource() async {
    if (!_initialized) {
      await refresh();
    }
    if (!_supported) return null;
    final id = await ShellBridge.instance.extDataControlCreateSource();
    if (id == 0) return null;
    return ExtDataControlSource(id);
  }

  Future<void> setSelection(int? sourceId) =>
      ShellBridge.instance.extDataControlSetSelection(sourceId);

  Future<void> setPrimarySelection(int? sourceId) =>
      ShellBridge.instance.extDataControlSetPrimarySelection(sourceId);

  ExtDataControlOffer? offer(int offerId) {
    if (!_offers.containsKey(offerId)) return null;
    return ExtDataControlOffer(offerId);
  }

  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await _dataOfferController.close();
    await _selectionController.close();
    await _primarySelectionController.close();
    await _offerController.close();
    await _sourceSendController.close();
    await _sourceCancelledController.close();
    await _finishedController.close();
  }
}
