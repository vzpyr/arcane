import 'dart:ffi';

import 'package:ffi/ffi.dart';

import 'pipewire_exceptions.dart';

const int spaIoIn = 1 << 0;
const int spaIoOut = 1 << 1;
const int spaIoErr = 1 << 2;
const int spaIoHup = 1 << 3;

const int spaParamProps = 2;
const int spaParamEnumFormat = 3;
const int spaParamEnumProfile = 8;
const int spaParamProfile = 9;
const int spaParamEnumRoute = 12;
const int spaParamRoute = 13;
const int spaParamInfoRead = 1 << 1;

const int spaTypeObject = 15;
const int spaTypeObjectProps = 0x40002;
const int spaTypeObjectFormat = 0x40003;
const int spaTypeObjectParamProfile = 0x40007;
const int spaTypeObjectParamRoute = 0x40009;

const int spaFormatMediaType = 1;
const int spaFormatMediaSubtype = 2;
const int spaFormatAudioFormat = 0x10001;
const int spaFormatAudioRate = 0x10003;
const int spaFormatAudioChannels = 0x10004;
const int spaMediaTypeAudio = 1;
const int spaMediaSubtypeRaw = 1;
const int spaAudioFormatF32Le = 0x11b;
const int spaAudioFormatF32Be = 0x11c;

const int spaPropVolume = 0x10003;
const int spaPropMute = 0x10004;
const int spaPropChannelVolumes = 0x10008;
const int spaPropChannelMap = 0x1000b;

const int pwDirectionInput = 0;
const int pwStreamFlagAutoconnect = 1 << 0;
const int pwStreamFlagMapBuffers = 1 << 2;
const int pwIdAny = 0xffffffff;

const String pipewireNodeInterface = 'PipeWire:Interface:Node';
const String pipewireDeviceInterface = 'PipeWire:Interface:Device';
const String pipewirePortInterface = 'PipeWire:Interface:Port';
const String pipewireLinkInterface = 'PipeWire:Interface:Link';
const String pipewireMetadataInterface = 'PipeWire:Interface:Metadata';

final class SpaDictItem extends Struct {
  external Pointer<Utf8> key;
  external Pointer<Utf8> value;
}

final class SpaDict extends Struct {
  @Uint32()
  external int flags;

  @Uint32()
  external int nItems;

  external Pointer<SpaDictItem> items;
}

final class SpaList extends Struct {
  external Pointer<SpaList> next;
  external Pointer<SpaList> prev;
}

final class SpaCallbacks extends Struct {
  external Pointer<Void> funcs;
  external Pointer<Void> data;
}

final class SpaHook extends Struct {
  external SpaList link;
  external SpaCallbacks cb;
  external Pointer<NativeFunction<Void Function(Pointer<SpaHook>)>> removed;
  external Pointer<Void> priv;
}

final class SpaInterface extends Struct {
  external Pointer<Utf8> type;

  @Uint32()
  external int version;

  external SpaCallbacks cb;
}

final class SpaParamInfo extends Struct {
  @Uint32()
  external int id;

  @Uint32()
  external int flags;

  @Uint32()
  external int user;

  @Int32()
  external int seq;

  @Uint32()
  external int padding0;

  @Uint32()
  external int padding1;

  @Uint32()
  external int padding2;

  @Uint32()
  external int padding3;
}

final class SpaPod extends Struct {
  @Uint32()
  external int size;

  @Uint32()
  external int type;
}

final class SpaPodProp extends Struct {
  @Uint32()
  external int key;

  @Uint32()
  external int flags;

  external SpaPod value;
}

final class SpaPodObjectBody extends Struct {
  @Uint32()
  external int type;

  @Uint32()
  external int id;
}

final class SpaPodArrayBody extends Struct {
  external SpaPod child;
}

final class PwNodeInfo extends Struct {
  @Uint32()
  external int id;

  @Uint32()
  external int maxInputPorts;

  @Uint32()
  external int maxOutputPorts;

  @Uint64()
  external int changeMask;

  @Uint32()
  external int nInputPorts;

  @Uint32()
  external int nOutputPorts;

  @Int32()
  external int state;

  external Pointer<Utf8> error;

  external Pointer<SpaDict> props;

  external Pointer<SpaParamInfo> params;

  @Uint32()
  external int nParams;
}

final class PwCoreInfo extends Struct {
  @Uint32()
  external int id;

  @Uint32()
  external int cookie;

  external Pointer<Utf8> userName;

  external Pointer<Utf8> hostName;

  external Pointer<Utf8> version;

  external Pointer<Utf8> name;

  @Uint64()
  external int changeMask;

  external Pointer<SpaDict> props;
}

final class PwNodeEvents extends Struct {
  @Uint32()
  external int version;

  external Pointer<NativeFunction<PwNodeInfoNative>> info;

  external Pointer<NativeFunction<PwNodeParamNative>> param;
}

final class PwDeviceInfo extends Struct {
  @Uint32()
  external int id;

  @Uint64()
  external int changeMask;

  external Pointer<SpaDict> props;

  external Pointer<SpaParamInfo> params;

  @Uint32()
  external int nParams;
}

final class PwDeviceEvents extends Struct {
  @Uint32()
  external int version;

  external Pointer<NativeFunction<PwDeviceInfoNative>> info;

  external Pointer<NativeFunction<PwDeviceParamNative>> param;
}

final class PwPortInfo extends Struct {
  @Uint32()
  external int id;

  @Int32()
  external int direction;

  @Uint64()
  external int changeMask;

  external Pointer<SpaDict> props;

  external Pointer<SpaParamInfo> params;

  @Uint32()
  external int nParams;
}

final class PwPortEvents extends Struct {
  @Uint32()
  external int version;

  external Pointer<NativeFunction<PwPortInfoNative>> info;

  external Pointer<NativeFunction<PwPortParamNative>> param;
}

final class PwLinkInfo extends Struct {
  @Uint32()
  external int id;

  @Uint32()
  external int outputNodeId;

  @Uint32()
  external int outputPortId;

  @Uint32()
  external int inputNodeId;

  @Uint32()
  external int inputPortId;

  @Uint64()
  external int changeMask;

  @Int32()
  external int state;

  external Pointer<Utf8> error;

  external Pointer<SpaPod> format;

  external Pointer<SpaDict> props;
}

final class PwLinkEvents extends Struct {
  @Uint32()
  external int version;

  external Pointer<NativeFunction<PwLinkInfoNative>> info;
}

final class SpaChunk extends Struct {
  @Uint32()
  external int offset;

  @Uint32()
  external int size;

  @Int32()
  external int stride;

  @Int32()
  external int flags;
}

final class SpaData extends Struct {
  @Uint32()
  external int type;

  @Uint32()
  external int flags;

  @Int64()
  external int fd;

  @Uint32()
  external int mapoffset;

  @Uint32()
  external int maxsize;

  external Pointer<Void> data;

  external Pointer<SpaChunk> chunk;
}

final class SpaBuffer extends Struct {
  @Uint32()
  external int nMetas;

  @Uint32()
  external int nDatas;

  external Pointer<Void> metas;

  external Pointer<SpaData> datas;
}

final class PwBuffer extends Struct {
  external Pointer<SpaBuffer> buffer;

  external Pointer<Void> userData;

  @Uint64()
  external int size;

  @Uint64()
  external int requested;

  @Uint64()
  external int time;
}

final class PwStreamEvents extends Struct {
  @Uint32()
  external int version;

  external Pointer<NativeFunction<PwStreamDestroyNative>> destroy;

  external Pointer<NativeFunction<PwStreamStateChangedNative>> stateChanged;

  external Pointer<Void> controlInfo;

  external Pointer<Void> ioChanged;

  external Pointer<Void> paramChanged;

  external Pointer<Void> addBuffer;

  external Pointer<Void> removeBuffer;

  external Pointer<NativeFunction<PwStreamProcessNative>> process;

  external Pointer<Void> drained;

  external Pointer<Void> command;

  external Pointer<Void> triggerDone;
}

final class PwCoreEvents extends Struct {
  @Uint32()
  external int version;

  external Pointer<NativeFunction<PwCoreInfoNative>> info;

  external Pointer<NativeFunction<PwCoreDoneNative>> done;

  external Pointer<NativeFunction<PwCorePingNative>> ping;

  external Pointer<NativeFunction<PwCoreErrorNative>> error;

  external Pointer<NativeFunction<PwCoreRemoveIdNative>> removeId;

  external Pointer<NativeFunction<PwCoreBoundIdNative>> boundId;

  external Pointer<NativeFunction<PwCoreAddMemNative>> addMem;

  external Pointer<NativeFunction<PwCoreRemoveMemNative>> removeMem;

  external Pointer<NativeFunction<PwCoreBoundPropsNative>> boundProps;
}

final class PwRegistryEvents extends Struct {
  @Uint32()
  external int version;

  external Pointer<NativeFunction<PwRegistryGlobalNative>> global;

  external Pointer<NativeFunction<PwRegistryGlobalRemoveNative>> globalRemove;
}

final class PwMetadataEvents extends Struct {
  @Uint32()
  external int version;

  external Pointer<NativeFunction<PwMetadataPropertyNative>> property;
}

final class PwMetadataMethods extends Struct {
  @Uint32()
  external int version;

  external Pointer<NativeFunction<PwMetadataAddListenerNative>> addListener;

  external Pointer<NativeFunction<PwMetadataSetPropertyNative>> setProperty;

  external Pointer<NativeFunction<PwMetadataClearNative>> clear;
}

final class SpaSource extends Struct {
  external Pointer<Void> loop;
  external Pointer<NativeFunction<Void Function(Pointer<SpaSource>)>> func;
  external Pointer<Void> data;
  @Int32()
  external int fd;
  @Uint32()
  external int mask;
  @Uint32()
  external int rmask;
  external Pointer<Void> priv;
}

typedef SpaSourceIoNative = Void Function(
  Pointer<Void> data,
  Int32 fd,
  Uint32 mask,
);

typedef SpaSourceIdleNative = Void Function(Pointer<Void> data);

typedef PwNodeInfoNative = Void Function(
  Pointer<Void> data,
  Pointer<PwNodeInfo> info,
);

typedef PwNodeParamNative = Void Function(
  Pointer<Void> data,
  Int32 seq,
  Uint32 id,
  Uint32 index,
  Uint32 next,
  Pointer<SpaPod> param,
);

typedef PwDeviceInfoNative = Void Function(
  Pointer<Void> data,
  Pointer<PwDeviceInfo> info,
);

typedef PwDeviceParamNative = Void Function(
  Pointer<Void> data,
  Int32 seq,
  Uint32 id,
  Uint32 index,
  Uint32 next,
  Pointer<SpaPod> param,
);

typedef PwPortInfoNative = Void Function(
  Pointer<Void> data,
  Pointer<PwPortInfo> info,
);

typedef PwPortParamNative = Void Function(
  Pointer<Void> data,
  Int32 seq,
  Uint32 id,
  Uint32 index,
  Uint32 next,
  Pointer<SpaPod> param,
);

typedef PwLinkInfoNative = Void Function(
  Pointer<Void> data,
  Pointer<PwLinkInfo> info,
);

typedef PwStreamDestroyNative = Void Function(Pointer<Void> data);

typedef PwStreamStateChangedNative = Void Function(
  Pointer<Void> data,
  Int32 oldState,
  Int32 state,
  Pointer<Utf8> error,
);

typedef PwStreamProcessNative = Void Function(Pointer<Void> data);

typedef PwCoreInfoNative = Void Function(
  Pointer<Void> data,
  Pointer<PwCoreInfo> info,
);

typedef PwCoreDoneNative = Void Function(
  Pointer<Void> data,
  Uint32 id,
  Int32 seq,
);

typedef PwCorePingNative = Void Function(
  Pointer<Void> data,
  Uint32 id,
  Int32 seq,
);

typedef PwCoreErrorNative = Void Function(
  Pointer<Void> data,
  Uint32 id,
  Int32 seq,
  Int32 res,
  Pointer<Utf8> message,
);

typedef PwCoreRemoveIdNative = Void Function(
  Pointer<Void> data,
  Uint32 id,
);

typedef PwCoreBoundIdNative = Void Function(
  Pointer<Void> data,
  Uint32 id,
  Uint32 globalId,
);

typedef PwCoreAddMemNative = Void Function(
  Pointer<Void> data,
  Uint32 id,
  Uint32 type,
  Int32 fd,
  Uint32 flags,
);

typedef PwCoreRemoveMemNative = Void Function(
  Pointer<Void> data,
  Uint32 id,
);

typedef PwCoreBoundPropsNative = Void Function(
  Pointer<Void> data,
  Uint32 id,
  Uint32 globalId,
  Pointer<SpaDict> props,
);

typedef PwRegistryGlobalNative = Void Function(
  Pointer<Void> data,
  Uint32 id,
  Uint32 permissions,
  Pointer<Utf8> type,
  Uint32 version,
  Pointer<SpaDict> props,
);

typedef PwRegistryGlobalRemoveNative = Void Function(
  Pointer<Void> data,
  Uint32 id,
);

typedef PwMetadataPropertyNative = Int32 Function(
  Pointer<Void> data,
  Uint32 subject,
  Pointer<Utf8> key,
  Pointer<Utf8> type,
  Pointer<Utf8> value,
);

typedef PwMetadataAddListenerNative = Int32 Function(
  Pointer<Void> object,
  Pointer<SpaHook> listener,
  Pointer<PwMetadataEvents> events,
  Pointer<Void> data,
);

typedef PwMetadataSetPropertyNative = Int32 Function(
  Pointer<Void> object,
  Uint32 subject,
  Pointer<Utf8> key,
  Pointer<Utf8> type,
  Pointer<Utf8> value,
);

typedef PwMetadataClearNative = Int32 Function(Pointer<Void> object);

typedef PwMetadataAddListenerDart = int Function(
  Pointer<Void> object,
  Pointer<SpaHook> listener,
  Pointer<PwMetadataEvents> events,
  Pointer<Void> data,
);

typedef PwMetadataSetPropertyDart = int Function(
  Pointer<Void> object,
  int subject,
  Pointer<Utf8> key,
  Pointer<Utf8> type,
  Pointer<Utf8> value,
);

typedef _PwInitNative = Void Function(
  Pointer<Int32> argc,
  Pointer<Pointer<Pointer<Utf8>>> argv,
);

typedef _PwInitDart = void Function(
  Pointer<Int32> argc,
  Pointer<Pointer<Pointer<Utf8>>> argv,
);

typedef _PwDeinitNative = Void Function();

typedef _PwDeinitDart = void Function();

typedef _PwGetLibraryVersionNative = Pointer<Utf8> Function();

typedef _PwGetLibraryVersionDart = Pointer<Utf8> Function();

typedef _PwMainLoopNewNative = Pointer<Void> Function(Pointer<SpaDict> props);

typedef _PwMainLoopNewDart = Pointer<Void> Function(Pointer<SpaDict> props);

typedef _PwMainLoopGetLoopNative = Pointer<Void> Function(Pointer<Void> loop);

typedef _PwMainLoopGetLoopDart = Pointer<Void> Function(Pointer<Void> loop);

typedef _PwMainLoopRunNative = Int32 Function(Pointer<Void> loop);

typedef _PwMainLoopRunDart = int Function(Pointer<Void> loop);

typedef _PwMainLoopQuitNative = Int32 Function(Pointer<Void> loop);

typedef _PwMainLoopQuitDart = int Function(Pointer<Void> loop);

typedef _PwMainLoopDestroyNative = Void Function(Pointer<Void> loop);

typedef _PwMainLoopDestroyDart = void Function(Pointer<Void> loop);

typedef _PwContextNewNative = Pointer<Void> Function(
  Pointer<Void> loop,
  Pointer<Void> properties,
  IntPtr userDataSize,
);

typedef _PwContextNewDart = Pointer<Void> Function(
  Pointer<Void> loop,
  Pointer<Void> properties,
  int userDataSize,
);

typedef _PwContextDestroyNative = Void Function(Pointer<Void> context);

typedef _PwContextDestroyDart = void Function(Pointer<Void> context);

typedef _PwContextConnectNative = Pointer<Void> Function(
  Pointer<Void> context,
  Pointer<Void> properties,
  IntPtr userDataSize,
);

typedef _PwContextConnectDart = Pointer<Void> Function(
  Pointer<Void> context,
  Pointer<Void> properties,
  int userDataSize,
);

typedef _PwCoreDisconnectNative = Int32 Function(Pointer<Void> core);

typedef _PwCoreDisconnectDart = int Function(Pointer<Void> core);

typedef _PwCoreAddListenerNative = Void Function(
  Pointer<Void> core,
  Pointer<SpaHook> listener,
  Pointer<PwCoreEvents> events,
  Pointer<Void> data,
);

typedef _PwCoreAddListenerDart = void Function(
  Pointer<Void> core,
  Pointer<SpaHook> listener,
  Pointer<PwCoreEvents> events,
  Pointer<Void> data,
);

typedef _PwCoreSyncNative = Int32 Function(
  Pointer<Void> core,
  Uint32 id,
  Int32 seq,
);

typedef _PwCoreSyncDart = int Function(Pointer<Void> core, int id, int seq);

typedef _PwCorePongNative = Int32 Function(
  Pointer<Void> core,
  Uint32 id,
  Int32 seq,
);

typedef _PwCorePongDart = int Function(Pointer<Void> core, int id, int seq);

typedef _PwCoreGetRegistryNative = Pointer<Void> Function(
  Pointer<Void> core,
  Uint32 version,
  IntPtr userDataSize,
);

typedef _PwCoreGetRegistryDart = Pointer<Void> Function(
  Pointer<Void> core,
  int version,
  int userDataSize,
);

typedef _PwRegistryAddListenerNative = Int32 Function(
  Pointer<Void> registry,
  Pointer<SpaHook> listener,
  Pointer<PwRegistryEvents> events,
  Pointer<Void> data,
);

typedef _PwRegistryAddListenerDart = int Function(
  Pointer<Void> registry,
  Pointer<SpaHook> listener,
  Pointer<PwRegistryEvents> events,
  Pointer<Void> data,
);

typedef _PwRegistryBindNative = Pointer<Void> Function(
  Pointer<Void> registry,
  Uint32 id,
  Pointer<Utf8> type,
  Uint32 version,
  IntPtr userDataSize,
);

typedef _PwRegistryBindDart = Pointer<Void> Function(
  Pointer<Void> registry,
  int id,
  Pointer<Utf8> type,
  int version,
  int userDataSize,
);

typedef _PwNodeAddListenerNative = Int32 Function(
  Pointer<Void> node,
  Pointer<SpaHook> listener,
  Pointer<PwNodeEvents> events,
  Pointer<Void> data,
);

typedef _PwNodeAddListenerDart = int Function(
  Pointer<Void> node,
  Pointer<SpaHook> listener,
  Pointer<PwNodeEvents> events,
  Pointer<Void> data,
);

typedef _PwNodeEnumParamsNative = Int32 Function(
  Pointer<Void> node,
  Int32 seq,
  Uint32 id,
  Uint32 start,
  Uint32 num,
  Pointer<SpaPod> filter,
);

typedef _PwNodeEnumParamsDart = int Function(
  Pointer<Void> node,
  int seq,
  int id,
  int start,
  int num,
  Pointer<SpaPod> filter,
);

typedef _PwNodeSubscribeParamsNative = Int32 Function(
  Pointer<Void> node,
  Pointer<Uint32> ids,
  Uint32 nIds,
);

typedef _PwNodeSubscribeParamsDart = int Function(
  Pointer<Void> node,
  Pointer<Uint32> ids,
  int nIds,
);

typedef _PwNodeSetParamNative = Int32 Function(
  Pointer<Void> node,
  Uint32 id,
  Uint32 flags,
  Pointer<SpaPod> param,
);

typedef _PwNodeSetParamDart = int Function(
  Pointer<Void> node,
  int id,
  int flags,
  Pointer<SpaPod> param,
);

typedef _PwDeviceAddListenerNative = Int32 Function(
  Pointer<Void> device,
  Pointer<SpaHook> listener,
  Pointer<PwDeviceEvents> events,
  Pointer<Void> data,
);

typedef _PwDeviceAddListenerDart = int Function(
  Pointer<Void> device,
  Pointer<SpaHook> listener,
  Pointer<PwDeviceEvents> events,
  Pointer<Void> data,
);

typedef _PwDeviceSubscribeParamsNative = Int32 Function(
  Pointer<Void> device,
  Pointer<Uint32> ids,
  Uint32 nIds,
);

typedef _PwDeviceSubscribeParamsDart = int Function(
  Pointer<Void> device,
  Pointer<Uint32> ids,
  int nIds,
);

typedef _PwDeviceEnumParamsNative = Int32 Function(
  Pointer<Void> device,
  Int32 seq,
  Uint32 id,
  Uint32 start,
  Uint32 num,
  Pointer<SpaPod> filter,
);

typedef _PwDeviceEnumParamsDart = int Function(
  Pointer<Void> device,
  int seq,
  int id,
  int start,
  int num,
  Pointer<SpaPod> filter,
);

typedef _PwDeviceSetParamNative = Int32 Function(
  Pointer<Void> device,
  Uint32 id,
  Uint32 flags,
  Pointer<SpaPod> param,
);

typedef _PwDeviceSetParamDart = int Function(
  Pointer<Void> device,
  int id,
  int flags,
  Pointer<SpaPod> param,
);

typedef _PwPortAddListenerNative = Int32 Function(
  Pointer<Void> port,
  Pointer<SpaHook> listener,
  Pointer<PwPortEvents> events,
  Pointer<Void> data,
);

typedef _PwPortAddListenerDart = int Function(
  Pointer<Void> port,
  Pointer<SpaHook> listener,
  Pointer<PwPortEvents> events,
  Pointer<Void> data,
);

typedef _PwLinkAddListenerNative = Int32 Function(
  Pointer<Void> link,
  Pointer<SpaHook> listener,
  Pointer<PwLinkEvents> events,
  Pointer<Void> data,
);

typedef _PwLinkAddListenerDart = int Function(
  Pointer<Void> link,
  Pointer<SpaHook> listener,
  Pointer<PwLinkEvents> events,
  Pointer<Void> data,
);

typedef _PwPropertiesNewStringNative = Pointer<Void> Function(
    Pointer<Utf8> args);

typedef _PwPropertiesNewStringDart = Pointer<Void> Function(Pointer<Utf8> args);

typedef _PwPropertiesFreeNative = Void Function(Pointer<Void> properties);

typedef _PwPropertiesFreeDart = void Function(Pointer<Void> properties);

typedef _PwStreamNewNative = Pointer<Void> Function(
  Pointer<Void> core,
  Pointer<Utf8> name,
  Pointer<Void> properties,
);

typedef _PwStreamNewDart = Pointer<Void> Function(
  Pointer<Void> core,
  Pointer<Utf8> name,
  Pointer<Void> properties,
);

typedef _PwStreamAddListenerNative = Void Function(
  Pointer<Void> stream,
  Pointer<SpaHook> listener,
  Pointer<PwStreamEvents> events,
  Pointer<Void> data,
);

typedef _PwStreamAddListenerDart = void Function(
  Pointer<Void> stream,
  Pointer<SpaHook> listener,
  Pointer<PwStreamEvents> events,
  Pointer<Void> data,
);

typedef _PwStreamConnectNative = Int32 Function(
  Pointer<Void> stream,
  Int32 direction,
  Uint32 targetId,
  Int32 flags,
  Pointer<Pointer<SpaPod>> params,
  Uint32 nParams,
);

typedef _PwStreamConnectDart = int Function(
  Pointer<Void> stream,
  int direction,
  int targetId,
  int flags,
  Pointer<Pointer<SpaPod>> params,
  int nParams,
);

typedef _PwStreamDisconnectNative = Int32 Function(Pointer<Void> stream);

typedef _PwStreamDisconnectDart = int Function(Pointer<Void> stream);

typedef _PwStreamDestroyNative = Void Function(Pointer<Void> stream);

typedef _PwStreamDestroyDart = void Function(Pointer<Void> stream);

typedef _PwStreamDequeueBufferNative = Pointer<PwBuffer> Function(
  Pointer<Void> stream,
);

typedef _PwStreamDequeueBufferDart = Pointer<PwBuffer> Function(
  Pointer<Void> stream,
);

typedef _PwStreamQueueBufferNative = Int32 Function(
  Pointer<Void> stream,
  Pointer<PwBuffer> buffer,
);

typedef _PwStreamQueueBufferDart = int Function(
  Pointer<Void> stream,
  Pointer<PwBuffer> buffer,
);

typedef _PwStreamGetNodeIdNative = Uint32 Function(Pointer<Void> stream);

typedef _PwStreamGetNodeIdDart = int Function(Pointer<Void> stream);

typedef _PwCoreCreateObjectNative = Pointer<Void> Function(
  Pointer<Void> core,
  Pointer<Utf8> factoryName,
  Pointer<Utf8> type,
  Uint32 version,
  Pointer<SpaDict> props,
  IntPtr userDataSize,
);

typedef _PwCoreCreateObjectDart = Pointer<Void> Function(
  Pointer<Void> core,
  Pointer<Utf8> factoryName,
  Pointer<Utf8> type,
  int version,
  Pointer<SpaDict> props,
  int userDataSize,
);

typedef _PwRegistryDestroyNative = Int32 Function(
  Pointer<Void> registry,
  Uint32 id,
);

typedef _PwRegistryDestroyDart = int Function(
  Pointer<Void> registry,
  int id,
);

typedef _PwProxyDestroyNative = Void Function(Pointer<Void> proxy);

typedef _PwProxyDestroyDart = void Function(Pointer<Void> proxy);

typedef _PwLoopAddIoNative = Pointer<SpaSource> Function(
  Pointer<Void> loop,
  Int32 fd,
  Uint32 mask,
  Bool close,
  Pointer<NativeFunction<SpaSourceIoNative>> func,
  Pointer<Void> data,
);

typedef _PwLoopAddIoDart = Pointer<SpaSource> Function(
  Pointer<Void> loop,
  int fd,
  int mask,
  bool close,
  Pointer<NativeFunction<SpaSourceIoNative>> func,
  Pointer<Void> data,
);

typedef _PwLoopAddIdleNative = Pointer<SpaSource> Function(
  Pointer<Void> loop,
  Bool enabled,
  Pointer<NativeFunction<SpaSourceIdleNative>> func,
  Pointer<Void> data,
);

typedef _PwLoopAddIdleDart = Pointer<SpaSource> Function(
  Pointer<Void> loop,
  bool enabled,
  Pointer<NativeFunction<SpaSourceIdleNative>> func,
  Pointer<Void> data,
);

typedef _PwLoopEnableIdleNative = Int32 Function(
  Pointer<Void> loop,
  Pointer<SpaSource> source,
  Bool enabled,
);

typedef _PwLoopEnableIdleDart = int Function(
  Pointer<Void> loop,
  Pointer<SpaSource> source,
  bool enabled,
);

typedef _PwLoopDestroySourceNative = Void Function(
  Pointer<Void> loop,
  Pointer<SpaSource> source,
);

typedef _PwLoopDestroySourceDart = void Function(
  Pointer<Void> loop,
  Pointer<SpaSource> source,
);

class PipewireBindings {
  PipewireBindings({DynamicLibrary? library})
      : _library = library ?? _openLibrary();

  final DynamicLibrary _library;

  static bool get isAvailable {
    try {
      _openLibrary();
      return true;
    } catch (_) {
      return false;
    }
  }

  static DynamicLibrary _openLibrary() {
    try {
      return DynamicLibrary.open('libpipewire-0.3.so.0');
    } catch (_) {
      try {
        return DynamicLibrary.open('libpipewire-0.3.so');
      } catch (error) {
        throw PipewireLibraryException(
          'libpipewire-0.3 is not installed',
          cause: error,
        );
      }
    }
  }

  late final _PwInitDart _pwInit =
      _library.lookupFunction<_PwInitNative, _PwInitDart>('pw_init');

  late final _PwDeinitDart _pwDeinit =
      _library.lookupFunction<_PwDeinitNative, _PwDeinitDart>('pw_deinit');

  late final _PwGetLibraryVersionDart _pwGetLibraryVersion = _library
      .lookupFunction<_PwGetLibraryVersionNative, _PwGetLibraryVersionDart>(
          'pw_get_library_version');

  late final _PwMainLoopNewDart _pwMainLoopNew =
      _library.lookupFunction<_PwMainLoopNewNative, _PwMainLoopNewDart>(
    'pw_main_loop_new',
  );

  late final _PwMainLoopGetLoopDart _pwMainLoopGetLoop =
      _library.lookupFunction<_PwMainLoopGetLoopNative, _PwMainLoopGetLoopDart>(
          'pw_main_loop_get_loop');

  late final _PwMainLoopRunDart _pwMainLoopRun =
      _library.lookupFunction<_PwMainLoopRunNative, _PwMainLoopRunDart>(
    'pw_main_loop_run',
  );

  late final _PwMainLoopQuitDart _pwMainLoopQuit =
      _library.lookupFunction<_PwMainLoopQuitNative, _PwMainLoopQuitDart>(
    'pw_main_loop_quit',
  );

  late final _PwMainLoopDestroyDart _pwMainLoopDestroy =
      _library.lookupFunction<_PwMainLoopDestroyNative, _PwMainLoopDestroyDart>(
          'pw_main_loop_destroy');

  late final _PwContextNewDart _pwContextNew =
      _library.lookupFunction<_PwContextNewNative, _PwContextNewDart>(
    'pw_context_new',
  );

  late final _PwContextDestroyDart _pwContextDestroy =
      _library.lookupFunction<_PwContextDestroyNative, _PwContextDestroyDart>(
          'pw_context_destroy');

  late final _PwContextConnectDart _pwContextConnect =
      _library.lookupFunction<_PwContextConnectNative, _PwContextConnectDart>(
    'pw_context_connect',
  );

  late final _PwCoreDisconnectDart _pwCoreDisconnect =
      _library.lookupFunction<_PwCoreDisconnectNative, _PwCoreDisconnectDart>(
    'pw_core_disconnect',
  );

  late final _PwCoreAddListenerDart _pwCoreAddListener =
      _library.lookupFunction<_PwCoreAddListenerNative, _PwCoreAddListenerDart>(
          'pw_core_add_listener');

  late final _PwCoreSyncDart _pwCoreSync =
      _library.lookupFunction<_PwCoreSyncNative, _PwCoreSyncDart>(
    'pw_core_sync',
  );

  late final _PwCorePongDart _pwCorePong =
      _library.lookupFunction<_PwCorePongNative, _PwCorePongDart>(
    'pw_core_pong',
  );

  late final _PwCoreGetRegistryDart _pwCoreGetRegistry =
      _library.lookupFunction<_PwCoreGetRegistryNative, _PwCoreGetRegistryDart>(
          'pw_core_get_registry');

  late final _PwRegistryAddListenerDart _pwRegistryAddListener = _library
      .lookupFunction<_PwRegistryAddListenerNative, _PwRegistryAddListenerDart>(
          'pw_registry_add_listener');

  late final _PwRegistryBindDart _pwRegistryBind =
      _library.lookupFunction<_PwRegistryBindNative, _PwRegistryBindDart>(
    'pw_registry_bind',
  );

  late final _PwNodeAddListenerDart _pwNodeAddListener =
      _library.lookupFunction<_PwNodeAddListenerNative, _PwNodeAddListenerDart>(
          'pw_node_add_listener');

  late final _PwNodeEnumParamsDart _pwNodeEnumParams =
      _library.lookupFunction<_PwNodeEnumParamsNative, _PwNodeEnumParamsDart>(
    'pw_node_enum_params',
  );

  late final _PwNodeSubscribeParamsDart _pwNodeSubscribeParams = _library
      .lookupFunction<_PwNodeSubscribeParamsNative, _PwNodeSubscribeParamsDart>(
          'pw_node_subscribe_params');

  late final _PwNodeSetParamDart _pwNodeSetParam =
      _library.lookupFunction<_PwNodeSetParamNative, _PwNodeSetParamDart>(
    'pw_node_set_param',
  );

  late final _PwDeviceAddListenerDart _pwDeviceAddListener = _library
      .lookupFunction<_PwDeviceAddListenerNative, _PwDeviceAddListenerDart>(
          'pw_device_add_listener');

  late final _PwDeviceSubscribeParamsDart _pwDeviceSubscribeParams =
      _library.lookupFunction<_PwDeviceSubscribeParamsNative,
          _PwDeviceSubscribeParamsDart>('pw_device_subscribe_params');

  late final _PwDeviceEnumParamsDart _pwDeviceEnumParams = _library
      .lookupFunction<_PwDeviceEnumParamsNative, _PwDeviceEnumParamsDart>(
          'pw_device_enum_params');

  late final _PwDeviceSetParamDart _pwDeviceSetParam =
      _library.lookupFunction<_PwDeviceSetParamNative, _PwDeviceSetParamDart>(
    'pw_device_set_param',
  );

  late final _PwPortAddListenerDart _pwPortAddListener =
      _library.lookupFunction<_PwPortAddListenerNative, _PwPortAddListenerDart>(
          'pw_port_add_listener');

  late final _PwLinkAddListenerDart _pwLinkAddListener =
      _library.lookupFunction<_PwLinkAddListenerNative, _PwLinkAddListenerDart>(
          'pw_link_add_listener');

  late final _PwPropertiesNewStringDart _pwPropertiesNewString = _library
      .lookupFunction<_PwPropertiesNewStringNative, _PwPropertiesNewStringDart>(
          'pw_properties_new_string');

  late final _PwPropertiesFreeDart _pwPropertiesFree =
      _library.lookupFunction<_PwPropertiesFreeNative, _PwPropertiesFreeDart>(
          'pw_properties_free');

  late final _PwStreamNewDart _pwStreamNew =
      _library.lookupFunction<_PwStreamNewNative, _PwStreamNewDart>(
    'pw_stream_new',
  );

  late final _PwStreamAddListenerDart _pwStreamAddListener = _library
      .lookupFunction<_PwStreamAddListenerNative, _PwStreamAddListenerDart>(
          'pw_stream_add_listener');

  late final _PwStreamConnectDart _pwStreamConnect =
      _library.lookupFunction<_PwStreamConnectNative, _PwStreamConnectDart>(
    'pw_stream_connect',
  );

  late final _PwStreamDisconnectDart _pwStreamDisconnect = _library
      .lookupFunction<_PwStreamDisconnectNative, _PwStreamDisconnectDart>(
          'pw_stream_disconnect');

  late final _PwStreamDestroyDart _pwStreamDestroy =
      _library.lookupFunction<_PwStreamDestroyNative, _PwStreamDestroyDart>(
    'pw_stream_destroy',
  );

  late final _PwStreamDequeueBufferDart _pwStreamDequeueBuffer = _library
      .lookupFunction<_PwStreamDequeueBufferNative, _PwStreamDequeueBufferDart>(
          'pw_stream_dequeue_buffer');

  late final _PwStreamQueueBufferDart _pwStreamQueueBuffer = _library
      .lookupFunction<_PwStreamQueueBufferNative, _PwStreamQueueBufferDart>(
          'pw_stream_queue_buffer');

  late final _PwStreamGetNodeIdDart _pwStreamGetNodeId =
      _library.lookupFunction<_PwStreamGetNodeIdNative, _PwStreamGetNodeIdDart>(
          'pw_stream_get_node_id');

  late final _PwCoreCreateObjectDart _pwCoreCreateObject = _library
      .lookupFunction<_PwCoreCreateObjectNative, _PwCoreCreateObjectDart>(
          'pw_core_create_object');

  late final _PwRegistryDestroyDart _pwRegistryDestroy =
      _library.lookupFunction<_PwRegistryDestroyNative, _PwRegistryDestroyDart>(
    'pw_registry_destroy',
  );

  late final _PwProxyDestroyDart _pwProxyDestroy =
      _library.lookupFunction<_PwProxyDestroyNative, _PwProxyDestroyDart>(
    'pw_proxy_destroy',
  );

  late final _PwLoopAddIoDart _pwLoopAddIo =
      _library.lookupFunction<_PwLoopAddIoNative, _PwLoopAddIoDart>(
    'pw_loop_add_io',
  );

  late final _PwLoopAddIdleDart _pwLoopAddIdle =
      _library.lookupFunction<_PwLoopAddIdleNative, _PwLoopAddIdleDart>(
    'pw_loop_add_idle',
  );

  late final _PwLoopEnableIdleDart _pwLoopEnableIdle =
      _library.lookupFunction<_PwLoopEnableIdleNative, _PwLoopEnableIdleDart>(
    'pw_loop_enable_idle',
  );

  late final _PwLoopDestroySourceDart _pwLoopDestroySource = _library
      .lookupFunction<_PwLoopDestroySourceNative, _PwLoopDestroySourceDart>(
          'pw_loop_destroy_source');

  String get libraryVersion {
    final pointer = _pwGetLibraryVersion();
    if (pointer == nullptr) return '';
    return pointer.toDartString();
  }

  void init() {
    final argc = calloc<Int32>();
    final argv = calloc<Pointer<Pointer<Utf8>>>();
    try {
      argc.value = 0;
      argv.value = nullptr;
      _pwInit(argc, argv);
    } finally {
      calloc.free(argc);
      calloc.free(argv);
    }
  }

  void deinit() => _pwDeinit();

  Pointer<Void> mainLoopNew() => _pwMainLoopNew(nullptr);

  Pointer<Void> mainLoopGetLoop(Pointer<Void> mainLoop) =>
      _pwMainLoopGetLoop(mainLoop);

  int mainLoopRun(Pointer<Void> mainLoop) => _pwMainLoopRun(mainLoop);

  int mainLoopQuit(Pointer<Void> mainLoop) => _pwMainLoopQuit(mainLoop);

  void mainLoopDestroy(Pointer<Void> mainLoop) => _pwMainLoopDestroy(mainLoop);

  Pointer<Void> contextNew(Pointer<Void> loop) =>
      _pwContextNew(loop, nullptr, 0);

  void contextDestroy(Pointer<Void> context) => _pwContextDestroy(context);

  Pointer<Void> contextConnect(Pointer<Void> context) =>
      _pwContextConnect(context, nullptr, 0);

  int coreDisconnect(Pointer<Void> core) => _pwCoreDisconnect(core);

  void coreAddListener(
    Pointer<Void> core,
    Pointer<SpaHook> hook,
    Pointer<PwCoreEvents> events,
  ) =>
      _pwCoreAddListener(core, hook, events, nullptr);

  int coreSync(Pointer<Void> core, int id, int seq) =>
      _pwCoreSync(core, id, seq);

  int corePong(Pointer<Void> core, int id, int seq) =>
      _pwCorePong(core, id, seq);

  Pointer<Void> coreGetRegistry(Pointer<Void> core) =>
      _pwCoreGetRegistry(core, 3, 0);

  int registryAddListener(
    Pointer<Void> registry,
    Pointer<SpaHook> hook,
    Pointer<PwRegistryEvents> events,
  ) =>
      _pwRegistryAddListener(registry, hook, events, nullptr);

  Pointer<Void> registryBind(
    Pointer<Void> registry,
    int id,
    String type,
    int version,
  ) {
    final pointer = type.toNativeUtf8();
    try {
      return _pwRegistryBind(registry, id, pointer, version, 0);
    } finally {
      malloc.free(pointer);
    }
  }

  int nodeAddListener(
    Pointer<Void> node,
    Pointer<SpaHook> hook,
    Pointer<PwNodeEvents> events,
    int id,
  ) =>
      _pwNodeAddListener(
        node,
        hook,
        events,
        Pointer<Void>.fromAddress(id),
      );

  int nodeEnumParams(Pointer<Void> node, int seq, int id) =>
      _pwNodeEnumParams(node, seq, id, 0, 1, nullptr);

  int nodeSubscribeParams(Pointer<Void> node, int id) {
    final ids = calloc<Uint32>();
    try {
      ids.value = id;
      return _pwNodeSubscribeParams(node, ids, 1);
    } finally {
      calloc.free(ids);
    }
  }

  int nodeSetParam(Pointer<Void> node, int id, Pointer<SpaPod> param) =>
      _pwNodeSetParam(node, id, 0, param);

  int deviceAddListener(
    Pointer<Void> device,
    Pointer<SpaHook> hook,
    Pointer<PwDeviceEvents> events,
    int id,
  ) =>
      _pwDeviceAddListener(
        device,
        hook,
        events,
        Pointer<Void>.fromAddress(id),
      );

  int deviceSubscribeParams(Pointer<Void> device, List<int> ids) {
    if (ids.isEmpty) return 0;
    final pointer = calloc<Uint32>(ids.length);
    try {
      for (var index = 0; index < ids.length; index++) {
        pointer[index] = ids[index];
      }
      return _pwDeviceSubscribeParams(device, pointer, ids.length);
    } finally {
      calloc.free(pointer);
    }
  }

  int deviceEnumParams(Pointer<Void> device, int seq, int id) =>
      _pwDeviceEnumParams(device, seq, id, 0, 0xffffffff, nullptr);

  int deviceSetParam(
    Pointer<Void> device,
    int id,
    Pointer<SpaPod> param,
  ) =>
      _pwDeviceSetParam(device, id, 0, param);

  int portAddListener(
    Pointer<Void> port,
    Pointer<SpaHook> hook,
    Pointer<PwPortEvents> events,
    int id,
  ) =>
      _pwPortAddListener(
        port,
        hook,
        events,
        Pointer<Void>.fromAddress(id),
      );

  int linkAddListener(
    Pointer<Void> link,
    Pointer<SpaHook> hook,
    Pointer<PwLinkEvents> events,
    int id,
  ) =>
      _pwLinkAddListener(
        link,
        hook,
        events,
        Pointer<Void>.fromAddress(id),
      );

  Pointer<Void> streamNew(
    Pointer<Void> core,
    String name,
    String properties,
  ) {
    final namePointer = name.toNativeUtf8();
    final propertiesPointer = properties.toNativeUtf8();
    Pointer<Void> propertiesObject = nullptr;
    try {
      propertiesObject = _pwPropertiesNewString(propertiesPointer);
      if (propertiesObject == nullptr) {
        throw const PipewireException('Could not create stream properties');
      }
      final stream = _pwStreamNew(core, namePointer, propertiesObject);
      if (stream == nullptr) {
        _pwPropertiesFree(propertiesObject);
      }
      return stream;
    } finally {
      malloc.free(namePointer);
      malloc.free(propertiesPointer);
    }
  }

  void streamAddListener(
    Pointer<Void> stream,
    Pointer<SpaHook> hook,
    Pointer<PwStreamEvents> events,
    int id,
  ) =>
      _pwStreamAddListener(
        stream,
        hook,
        events,
        Pointer<Void>.fromAddress(id),
      );

  int streamConnect(
    Pointer<Void> stream,
    int direction,
    int targetId,
    int flags,
    Pointer<Pointer<SpaPod>> params,
    int nParams,
  ) =>
      _pwStreamConnect(stream, direction, targetId, flags, params, nParams);

  int streamDisconnect(Pointer<Void> stream) => _pwStreamDisconnect(stream);

  void streamDestroy(Pointer<Void> stream) => _pwStreamDestroy(stream);

  Pointer<PwBuffer> streamDequeueBuffer(Pointer<Void> stream) =>
      _pwStreamDequeueBuffer(stream);

  int streamQueueBuffer(Pointer<Void> stream, Pointer<PwBuffer> buffer) =>
      _pwStreamQueueBuffer(stream, buffer);

  int streamGetNodeId(Pointer<Void> stream) => _pwStreamGetNodeId(stream);

  Pointer<Void> coreCreateObject(
    Pointer<Void> core,
    String factoryName,
    String type,
    int version,
    Map<String, String> props,
  ) {
    final factoryPointer = factoryName.toNativeUtf8();
    final typePointer = type.toNativeUtf8();
    final keys = <Pointer<Utf8>>[];
    final values = <Pointer<Utf8>>[];
    final items = calloc<SpaDictItem>(props.length);
    final dict = calloc<SpaDict>();
    try {
      var index = 0;
      for (final entry in props.entries) {
        final key = entry.key.toNativeUtf8();
        final value = entry.value.toNativeUtf8();
        keys.add(key);
        values.add(value);
        (items + index).ref
          ..key = key
          ..value = value;
        index++;
      }
      dict.ref
        ..flags = 0
        ..nItems = props.length
        ..items = items;
      return _pwCoreCreateObject(
        core,
        factoryPointer,
        typePointer,
        version,
        dict,
        0,
      );
    } finally {
      for (final pointer in keys) {
        malloc.free(pointer);
      }
      for (final pointer in values) {
        malloc.free(pointer);
      }
      calloc.free(items);
      calloc.free(dict);
      malloc.free(factoryPointer);
      malloc.free(typePointer);
    }
  }

  int registryDestroy(Pointer<Void> registry, int id) =>
      _pwRegistryDestroy(registry, id);

  void proxyDestroy(Pointer<Void> proxy) => _pwProxyDestroy(proxy);

  Pointer<SpaSource> loopAddIo(
    Pointer<Void> loop,
    int fd,
    Pointer<NativeFunction<SpaSourceIoNative>> callback,
  ) =>
      _pwLoopAddIo(loop, fd, spaIoIn, false, callback, nullptr);

  Pointer<SpaSource> loopAddIdle(
    Pointer<Void> loop,
    Pointer<NativeFunction<SpaSourceIdleNative>> callback,
  ) =>
      _pwLoopAddIdle(loop, false, callback, nullptr);

  int loopEnableIdle(
          Pointer<Void> loop, Pointer<SpaSource> source, bool enabled) =>
      _pwLoopEnableIdle(loop, source, enabled);

  void loopDestroySource(Pointer<Void> loop, Pointer<SpaSource> source) =>
      _pwLoopDestroySource(loop, source);
}
