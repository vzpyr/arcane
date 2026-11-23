import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'bridge.dart';
import 'ext_data_control.dart';
import 'primary_selection.dart';

class ClipboardOfferEvent {
  final int offerId;
  final String? mimeType;

  const ClipboardOfferEvent({required this.offerId, this.mimeType});
}

class ClipboardSelectionEvent {
  final int? offerId;

  const ClipboardSelectionEvent({required this.offerId});
}

class DataSourceEvent {
  final int sourceId;
  final String? mimeType;
  final int? action;

  const DataSourceEvent({
    required this.sourceId,
    this.mimeType,
    this.action,
  });
}

class DataDeviceEvent {
  final int deviceId;
  final int? viewId;
  final int? offerId;
  final int? serial;
  final double? x;
  final double? y;
  final int? time;

  const DataDeviceEvent({
    required this.deviceId,
    this.viewId,
    this.offerId,
    this.serial,
    this.x,
    this.y,
    this.time,
  });
}

class DataOfferEvent {
  final int offerId;
  final String? mimeType;
  final int? actions;
  final int? action;

  const DataOfferEvent({
    required this.offerId,
    this.mimeType,
    this.actions,
    this.action,
  });
}

class DataSource {
  final int sourceId;

  const DataSource(this.sourceId);

  Future<void> offer(String mimeType) =>
      ShellBridge.instance.dataSourceOffer(sourceId, mimeType);

  Future<void> setData(String mimeType, Uint8List bytes) =>
      ShellBridge.instance.dataSourceSetData(sourceId, mimeType, bytes);

  Future<void> setActions(int actions) =>
      ShellBridge.instance.dataSourceSetActions(sourceId, actions);

  Future<void> destroy() => ShellBridge.instance.dataSourceDestroy(sourceId);

  Stream<DataSourceEvent> get onTarget => ShellBridge.instance
      .onEventNamed('dataSource.target')
      .where((event) => (event.data?['sourceId'] as num?)?.toInt() == sourceId)
      .map((event) => DataSourceEvent(
            sourceId: sourceId,
            mimeType: event.data?['mimeType'] as String?,
          ));

  Stream<DataSourceEvent> get onSend => ShellBridge.instance
      .onEventNamed('dataSource.send')
      .where((event) => (event.data?['sourceId'] as num?)?.toInt() == sourceId)
      .map((event) => DataSourceEvent(
            sourceId: sourceId,
            mimeType: event.data?['mimeType'] as String?,
          ));

  Stream<void> get onCancelled => ShellBridge.instance
      .onEventNamed('dataSource.cancelled')
      .where((event) => (event.data?['sourceId'] as num?)?.toInt() == sourceId)
      .map((_) {});

  Stream<void> get onDndDropPerformed => ShellBridge.instance
      .onEventNamed('dataSource.dndDropPerformed')
      .where((event) => (event.data?['sourceId'] as num?)?.toInt() == sourceId)
      .map((_) {});

  Stream<void> get onDndFinished => ShellBridge.instance
      .onEventNamed('dataSource.dndFinished')
      .where((event) => (event.data?['sourceId'] as num?)?.toInt() == sourceId)
      .map((_) {});

  Stream<int> get onAction => ShellBridge.instance
      .onEventNamed('dataSource.action')
      .where((event) => (event.data?['sourceId'] as num?)?.toInt() == sourceId)
      .map((event) => (event.data?['action'] as num?)?.toInt() ?? 0);
}

class DataDevice {
  final int deviceId;

  const DataDevice(this.deviceId);

  Future<void> startDrag({
    int? sourceId,
    required int viewId,
    int? iconViewId,
    required int serial,
  }) =>
      ShellBridge.instance.dataDeviceStartDrag(
        deviceId,
        sourceId: sourceId,
        viewId: viewId,
        iconViewId: iconViewId,
        serial: serial,
      );

  Future<void> setSelection({int? sourceId, required int serial}) =>
      ShellBridge.instance.dataDeviceSetSelection(
        deviceId,
        sourceId: sourceId,
        serial: serial,
      );

  Future<void> release() => ShellBridge.instance.dataDeviceRelease(deviceId);

  Stream<DataDeviceEvent> _events(String name) => ShellBridge.instance
          .onEventNamed(name)
          .where(
              (event) => (event.data?['deviceId'] as num?)?.toInt() == deviceId)
          .map((event) {
        final data = event.data ?? const <String, dynamic>{};
        return DataDeviceEvent(
          deviceId: deviceId,
          viewId: (data['viewId'] as num?)?.toInt(),
          offerId: (data['offerId'] as num?)?.toInt(),
          serial: (data['serial'] as num?)?.toInt(),
          x: (data['x'] as num?)?.toDouble(),
          y: (data['y'] as num?)?.toDouble(),
          time: (data['time'] as num?)?.toInt(),
        );
      });

  Stream<DataDeviceEvent> get onEnter => _events('dataDevice.enter');
  Stream<DataDeviceEvent> get onLeave => _events('dataDevice.leave');
  Stream<DataDeviceEvent> get onMotion => _events('dataDevice.motion');
  Stream<DataDeviceEvent> get onDrop => _events('dataDevice.drop');
  Stream<DataDeviceEvent> get onSelection => _events('dataDevice.selection');
  Stream<int> get onDataOffer => ShellBridge.instance
      .onEventNamed('dataOffer')
      .where((event) => (event.data?['deviceId'] as num?)?.toInt() == deviceId)
      .map((event) => (event.data?['offerId'] as num?)?.toInt() ?? 0);
}

class DataOffer {
  final int offerId;

  const DataOffer(this.offerId);

  Future<void> accept(int serial, {String? mimeType}) =>
      ShellBridge.instance.dataOfferAccept(offerId, serial, mimeType: mimeType);

  Future<Uint8List?> receive(String mimeType) =>
      ShellBridge.instance.dataOfferReceive(offerId, mimeType);

  Future<void> destroy() => ShellBridge.instance.dataOfferDestroy(offerId);

  Future<void> finish() => ShellBridge.instance.dataOfferFinish(offerId);

  Future<void> setActions(int actions, {int preferredAction = 0}) => ShellBridge
      .instance
      .dataOfferSetActions(offerId, actions, preferredAction: preferredAction);

  Stream<DataOfferEvent> get onOffer => ShellBridge.instance
      .onEventNamed('dataOffer.offer')
      .where((event) => (event.data?['offerId'] as num?)?.toInt() == offerId)
      .map((event) => DataOfferEvent(
            offerId: offerId,
            mimeType: event.data?['mimeType'] as String?,
          ));

  Stream<DataOfferEvent> get onSourceActions => ShellBridge.instance
      .onEventNamed('dataOffer.sourceActions')
      .where((event) => (event.data?['offerId'] as num?)?.toInt() == offerId)
      .map((event) => DataOfferEvent(
            offerId: offerId,
            actions: (event.data?['actions'] as num?)?.toInt(),
          ));

  Stream<DataOfferEvent> get onAction => ShellBridge.instance
      .onEventNamed('dataOffer.action')
      .where((event) => (event.data?['offerId'] as num?)?.toInt() == offerId)
      .map((event) => DataOfferEvent(
            offerId: offerId,
            action: (event.data?['action'] as num?)?.toInt(),
          ));
}

class DataControlSource {
  final int sourceId;

  const DataControlSource(this.sourceId);

  Future<void> offer(String mimeType) =>
      ShellBridge.instance.dataControlSourceOffer(sourceId, mimeType);

  Future<void> setData(String mimeType, Uint8List bytes) =>
      ShellBridge.instance.dataControlSourceSetData(sourceId, mimeType, bytes);

  Future<void> destroy() =>
      ShellBridge.instance.dataControlSourceDestroy(sourceId);

  Future<void> setSelection() =>
      ShellBridge.instance.dataControlSetSelection(sourceId);

  Future<void> setPrimarySelection() =>
      ShellBridge.instance.dataControlSetPrimarySelection(sourceId);

  Stream<DataSourceEvent> get onSend => ShellBridge.instance
      .onEventNamed('dataControlSource.send')
      .where((event) => (event.data?['sourceId'] as num?)?.toInt() == sourceId)
      .map((event) => DataSourceEvent(
            sourceId: sourceId,
            mimeType: event.data?['mimeType'] as String?,
          ));

  Stream<void> get onCancelled => ShellBridge.instance
      .onEventNamed('dataControlSource.cancelled')
      .where((event) => (event.data?['sourceId'] as num?)?.toInt() == sourceId)
      .map((_) {});
}

class DataControlOffer {
  final int offerId;

  const DataControlOffer(this.offerId);

  Future<Uint8List?> receive(String mimeType) =>
      ShellBridge.instance.dataControlOfferReceive(offerId, mimeType);

  Future<void> destroy() =>
      ShellBridge.instance.dataControlOfferDestroy(offerId);

  Stream<String> get onOffer => ShellBridge.instance
      .onEventNamed('dataControlOffer.offer')
      .where((event) => (event.data?['offerId'] as num?)?.toInt() == offerId)
      .map((event) => event.data?['mimeType'] as String? ?? '');
}

class GlobalClipboard {
  static final GlobalClipboard instance = GlobalClipboard._();

  GlobalClipboard._();

  Stream<List<String>> get onClipboardChanged =>
      ShellBridge.instance.onClipboardChanged;

  Future<List<String>> mimeTypes() =>
      ShellBridge.instance.getClipboardMimeTypes();

  Future<Uint8List?> read(String mimeType) =>
      ShellBridge.instance.getClipboardData(mimeType);

  Future<String?> readText() async {
    final mimes = await mimeTypes();
    final mime = mimes.firstWhere(
      (value) => value == 'text/plain;charset=utf-8',
      orElse: () => mimes.firstWhere(
        (value) => value.startsWith('text/'),
        orElse: () => '',
      ),
    );
    if (mime.isEmpty) {
      return ShellBridge.instance.getGlobalClipboardText();
    }
    final bytes = await read(mime);
    return bytes == null ? null : utf8.decode(bytes, allowMalformed: true);
  }

  Future<void> write(String mimeType, Uint8List bytes) =>
      ShellBridge.instance.setClipboardData(mimeType, bytes);

  Future<void> writeText(String text) async {
    final bytes = Uint8List.fromList(utf8.encode(text));
    await ShellBridge.instance.setClipboardMimeData({
      'text/plain;charset=utf-8': bytes,
      'text/plain': bytes,
      'UTF8_STRING': bytes,
      'STRING': bytes,
    });
  }

  Future<void> clear() => ShellBridge.instance.dataControlSetSelection(null);

  Future<List<String>> primaryMimeTypes() =>
      ShellBridge.instance.getPrimaryClipboardMimeTypes();

  Future<Uint8List?> readPrimary(String mimeType) =>
      ShellBridge.instance.getPrimaryClipboardData(mimeType);

  Future<String?> readPrimaryText() async {
    final bytes = await readPrimary('text/plain;charset=utf-8');
    return bytes == null ? null : utf8.decode(bytes, allowMalformed: true);
  }

  Future<void> writePrimary(String mimeType, Uint8List bytes) async {
    if (await _writePrimarySelection(mimeType, bytes)) return;
    if (await _writeExtPrimarySelection(mimeType, bytes)) return;
    final sourceId = await ShellBridge.instance.dataControlCreateSource();
    await ShellBridge.instance.dataControlSourceOffer(sourceId, mimeType);
    await ShellBridge.instance
        .dataControlSourceSetData(sourceId, mimeType, bytes);
    await ShellBridge.instance.dataControlSetPrimarySelection(sourceId);
  }

  Future<void> writePrimaryText(String text) async {
    final bytes = Uint8List.fromList(utf8.encode(text));
    const mimes = [
      'text/plain;charset=utf-8',
      'text/plain',
      'UTF8_STRING',
      'STRING',
    ];
    final data = {for (final mime in mimes) mime: bytes};
    if (await _writePrimarySelectionMimes(data)) return;
    if (await _writeExtPrimarySelectionMimes(data)) return;
    final sourceId = await ShellBridge.instance.dataControlCreateSource();
    for (final mime in mimes) {
      await ShellBridge.instance.dataControlSourceOffer(sourceId, mime);
      await ShellBridge.instance
          .dataControlSourceSetData(sourceId, mime, bytes);
    }
    await ShellBridge.instance.dataControlSetPrimarySelection(sourceId);
  }

  Future<void> clearPrimary() async {
    if (!PrimarySelection.instance.isInitialized) {
      await PrimarySelection.instance.refresh();
    }
    if (PrimarySelection.instance.supported) {
      await PrimarySelection.instance.setSelection(null, serial: 0);
      return;
    }
    if (!ExtDataControl.instance.isInitialized) {
      await ExtDataControl.instance.refresh();
    }
    if (ExtDataControl.instance.supported) {
      await ExtDataControl.instance.setPrimarySelection(null);
      return;
    }
    await ShellBridge.instance.dataControlSetPrimarySelection(null);
  }

  Future<bool> _writePrimarySelection(String mimeType, Uint8List bytes) async {
    return _writePrimarySelectionMimes({mimeType: bytes});
  }

  Future<bool> _writePrimarySelectionMimes(Map<String, Uint8List> data) async {
    if (!PrimarySelection.instance.isInitialized) {
      await PrimarySelection.instance.refresh();
    }
    if (!PrimarySelection.instance.supported) return false;
    final source = await PrimarySelection.instance.createSource();
    if (source == null) return false;
    for (final entry in data.entries) {
      await source.offer(entry.key);
      await source.setData(entry.key, entry.value);
    }
    await PrimarySelection.instance.setSelection(source.sourceId, serial: 0);
    return true;
  }

  Future<bool> _writeExtPrimarySelection(
      String mimeType, Uint8List bytes) async {
    return _writeExtPrimarySelectionMimes({mimeType: bytes});
  }

  Future<bool> _writeExtPrimarySelectionMimes(
      Map<String, Uint8List> data) async {
    if (!ExtDataControl.instance.isInitialized) {
      await ExtDataControl.instance.refresh();
    }
    if (!ExtDataControl.instance.supported) return false;
    final source = await ExtDataControl.instance.createSource();
    if (source == null) return false;
    for (final entry in data.entries) {
      await source.offer(entry.key);
      await source.setData(entry.key, entry.value);
    }
    await ExtDataControl.instance.setPrimarySelection(source.sourceId);
    return true;
  }

  Stream<ClipboardOfferEvent> get onOffer => ShellBridge.instance
      .onEventNamed('dataControlOffer.offer')
      .map((event) => ClipboardOfferEvent(
            offerId: (event.data?['offerId'] as num?)?.toInt() ?? 0,
            mimeType: event.data?['mimeType'] as String?,
          ));

  Stream<ClipboardSelectionEvent> get onSelection => ShellBridge.instance
      .onEventNamed('dataControl.selection')
      .map((event) => ClipboardSelectionEvent(
            offerId: (event.data?['offerId'] as num?)?.toInt(),
          ));

  Stream<ClipboardSelectionEvent> get onPrimarySelection => ShellBridge.instance
      .onEventNamed('dataControl.primarySelection')
      .map((event) => ClipboardSelectionEvent(
            offerId: (event.data?['offerId'] as num?)?.toInt(),
          ));

  Stream<void> get onFinished =>
      ShellBridge.instance.onEventNamed('dataControl.finished').map((_) {});

  Stream<int> get onDataOffer => ShellBridge.instance
      .onEventNamed('dataControlOffer')
      .map((event) => (event.data?['offerId'] as num?)?.toInt() ?? 0);
}
