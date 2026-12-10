import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'pam_models.dart';

const _pamSuccess = 0;
const _pamConvErr = 19;
const pamEstablishCred = 0x0002;
const pamDeleteCred = 0x0004;
const pamChangeExpiredAuthtok = 0x0020;

const _eintr = 4;
const _cancelSentinel = 0xFFFFFFFF;

final class _PamMessage extends Struct {
  @Int32()
  external int msgStyle;

  external Pointer<Utf8> msg;
}

final class _PamResponse extends Struct {
  external Pointer<Utf8> resp;

  @Int32()
  external int respRetcode;
}

final class _PamConv extends Struct {
  external Pointer<NativeFunction<_PamConvNative>> conv;

  external Pointer<Void> appdataPtr;
}

typedef _PamConvNative = Int32 Function(
  Int32 numMsg,
  Pointer<Pointer<_PamMessage>> msg,
  Pointer<Pointer<_PamResponse>> resp,
  Pointer<Void> appdata,
);

typedef _PamStartNative = Int32 Function(
  Pointer<Utf8> serviceName,
  Pointer<Utf8> user,
  Pointer<_PamConv> conversation,
  Pointer<Pointer<Void>> handle,
);

typedef _PamStartDart = int Function(
  Pointer<Utf8> serviceName,
  Pointer<Utf8> user,
  Pointer<_PamConv> conversation,
  Pointer<Pointer<Void>> handle,
);

typedef _PamEndNative = Int32 Function(Pointer<Void> handle, Int32 status);

typedef _PamEndDart = int Function(Pointer<Void> handle, int status);

typedef _PamAuthenticateNative = Int32 Function(
  Pointer<Void> handle,
  Int32 flags,
);

typedef _PamAuthenticateDart = int Function(
  Pointer<Void> handle,
  int flags,
);

typedef _PamAcctMgmtNative = Int32 Function(Pointer<Void> handle, Int32 flags);

typedef _PamAcctMgmtDart = int Function(Pointer<Void> handle, int flags);

typedef _PamChauthtokNative = Int32 Function(
  Pointer<Void> handle,
  Int32 flags,
);

typedef _PamChauthtokDart = int Function(
  Pointer<Void> handle,
  int flags,
);

typedef _PamSetCredNative = Int32 Function(Pointer<Void> handle, Int32 flags);

typedef _PamSetCredDart = int Function(Pointer<Void> handle, int flags);

typedef _PamOpenSessionNative = Int32 Function(
  Pointer<Void> handle,
  Int32 flags,
);

typedef _PamOpenSessionDart = int Function(Pointer<Void> handle, int flags);

typedef _PamCloseSessionNative = Int32 Function(
  Pointer<Void> handle,
  Int32 flags,
);

typedef _PamCloseSessionDart = int Function(Pointer<Void> handle, int flags);

typedef _PamSetItemNative = Int32 Function(
  Pointer<Void> handle,
  Int32 itemType,
  Pointer<Void> item,
);

typedef _PamSetItemDart = int Function(
  Pointer<Void> handle,
  int itemType,
  Pointer<Void> item,
);

typedef _PamGetItemNative = Int32 Function(
  Pointer<Void> handle,
  Int32 itemType,
  Pointer<Pointer<Void>> item,
);

typedef _PamGetItemDart = int Function(
  Pointer<Void> handle,
  int itemType,
  Pointer<Pointer<Void>> item,
);

typedef _PamStrerrorNative = Pointer<Utf8> Function(
  Pointer<Void> handle,
  Int32 code,
);

typedef _PamStrerrorDart = Pointer<Utf8> Function(
  Pointer<Void> handle,
  int code,
);

typedef _PipeNative = Int32 Function(Pointer<Int32> fds);
typedef _PipeDart = int Function(Pointer<Int32> fds);
typedef _ReadNative = IntPtr Function(
  Int32 fd,
  Pointer<Uint8> buffer,
  Size count,
);
typedef _ReadDart = int Function(
  int fd,
  Pointer<Uint8> buffer,
  int count,
);
typedef _WriteNative = IntPtr Function(
  Int32 fd,
  Pointer<Uint8> buffer,
  Size count,
);
typedef _WriteDart = int Function(
  int fd,
  Pointer<Uint8> buffer,
  int count,
);
typedef _CloseNative = Int32 Function(Int32 fd);
typedef _CloseDart = int Function(int fd);
typedef _ErrnoLocNative = Pointer<Int32> Function();
typedef _ErrnoLocDart = Pointer<Int32> Function();

class PamPipe {
  PamPipe._(this.readFd, this.writeFd);

  final int readFd;
  final int writeFd;

  static final DynamicLibrary _libc = DynamicLibrary.process();
  static final _PipeDart _pipe =
      _libc.lookupFunction<_PipeNative, _PipeDart>('pipe');
  static final _ReadDart _read =
      _libc.lookupFunction<_ReadNative, _ReadDart>('read');
  static final _WriteDart _write =
      _libc.lookupFunction<_WriteNative, _WriteDart>('write');
  static final _CloseDart _close =
      _libc.lookupFunction<_CloseNative, _CloseDart>('close');
  static final _ErrnoLocDart _errnoLoc =
      _libc.lookupFunction<_ErrnoLocNative, _ErrnoLocDart>('__errno_location');

  static PamPipe create() {
    final fds = calloc<Int32>(2);
    try {
      if (_pipe(fds) != 0) {
        throw const PamException(-1, 'Could not create PAM pipe');
      }
      return PamPipe._(fds[0], fds[1]);
    } finally {
      calloc.free(fds);
    }
  }

  static void closeFd(int fd) {
    if (fd >= 0) {
      _close(fd);
    }
  }

  static bool writeResponse(int writeFd, String value) {
    final encoded = utf8.encode(value);
    final total = 4 + encoded.length;
    final buf = calloc<Uint8>(total);
    try {
      final data = buf.asTypedList(total);
      final header = ByteData.sublistView(data, 0, 4);
      header.setUint32(0, encoded.length, Endian.host);
      data.setRange(4, total, encoded);
      return _writeExact(writeFd, buf, total);
    } finally {
      calloc.free(buf);
    }
  }

  static bool writeCancel(int writeFd) {
    final buf = calloc<Uint8>(4);
    try {
      final data = buf.asTypedList(4);
      ByteData.sublistView(data, 0, 4)
          .setUint32(0, _cancelSentinel, Endian.host);
      return _writeExact(writeFd, buf, 4);
    } finally {
      calloc.free(buf);
    }
  }

  static String? readResponse(int readFd) {
    final headerBuf = calloc<Uint8>(4);
    try {
      if (!_readExact(readFd, headerBuf, 4)) return null;
      final header = ByteData.sublistView(headerBuf.asTypedList(4), 0, 4);
      final length = header.getUint32(0, Endian.host);
      if (length == _cancelSentinel) return null;
      if (length == 0) return '';
      final bodyBuf = calloc<Uint8>(length);
      try {
        if (!_readExact(readFd, bodyBuf, length)) return null;
        return utf8.decode(
          bodyBuf.asTypedList(length),
          allowMalformed: true,
        );
      } finally {
        calloc.free(bodyBuf);
      }
    } finally {
      calloc.free(headerBuf);
    }
  }

  static bool _readExact(int fd, Pointer<Uint8> buf, int count) {
    var offset = 0;
    while (offset < count) {
      final n = _read(fd, buf + offset, count - offset);
      if (n > 0) {
        offset += n;
        continue;
      }
      if (n == 0) return false;
      if (_errnoLoc().value == _eintr) continue;
      return false;
    }
    return true;
  }

  static bool _writeExact(int fd, Pointer<Uint8> buf, int count) {
    var offset = 0;
    while (offset < count) {
      final n = _write(fd, buf + offset, count - offset);
      if (n > 0) {
        offset += n;
        continue;
      }
      if (n == 0) return false;
      if (_errnoLoc().value == _eintr) continue;
      return false;
    }
    return true;
  }
}

abstract interface class PamConversationHandler {
  List<PamMessageInfo> get messages;

  int callback(
    int numMsg,
    Pointer<Pointer<_PamMessage>> msg,
    Pointer<Pointer<_PamResponse>> resp,
    Pointer<Void> appdata,
  );
}

class PamConversation implements PamConversationHandler {
  PamConversation({
    required this.username,
    required this.password,
    List<String>? responses,
  }) : _responses = [...?responses];

  final String username;
  final String password;
  final List<String> _responses;

  @override
  final List<PamMessageInfo> messages = [];

  bool unsupported = false;

  String? _nextResponse() {
    if (_responses.isEmpty) return null;
    return _responses.removeAt(0);
  }

  String? _responseFor(PamPromptStyle style, String text) {
    return switch (style) {
      PamPromptStyle.echoOff => _nextResponse() ?? password,
      PamPromptStyle.echoOn => _nextResponse() ?? username,
      PamPromptStyle.error || PamPromptStyle.textInfo => null,
      PamPromptStyle.binary || PamPromptStyle.unknown => () {
          unsupported = true;
          return null;
        }(),
    };
  }

  @override
  int callback(
    int numMsg,
    Pointer<Pointer<_PamMessage>> msg,
    Pointer<Pointer<_PamResponse>> resp,
    Pointer<Void> appdata,
  ) {
    if (numMsg <= 0) {
      resp.value = nullptr;
      return _pamSuccess;
    }
    final responses = calloc<_PamResponse>(numMsg);
    final allocated = <Pointer<Utf8>>[];
    try {
      for (var index = 0; index < numMsg; index++) {
        final message = msg[index].ref;
        final style = pamPromptStyleFromCode(message.msgStyle);
        final text = message.msg == nullptr ? '' : message.msg.toDartString();
        messages.add(PamMessageInfo(style: style, text: text));
        final response = _responseFor(style, text);
        final entry = (responses + index).ref;
        if (response == null) {
          entry.resp = nullptr;
        } else {
          final pointer = response.toNativeUtf8(allocator: malloc);
          allocated.add(pointer);
          entry.resp = pointer;
        }
        entry.respRetcode = 0;
      }
      if (unsupported) {
        _freeResponses(allocated, responses);
        resp.value = nullptr;
        return _pamConvErr;
      }
      resp.value = responses;
      return _pamSuccess;
    } catch (_) {
      _freeResponses(allocated, responses);
      resp.value = nullptr;
      return _pamConvErr;
    }
  }
}

class PamStreamingConversation implements PamConversationHandler {
  PamStreamingConversation({
    required this.replyPort,
    required this.readFd,
  });

  final SendPort replyPort;
  final int readFd;

  @override
  final List<PamMessageInfo> messages = [];

  @override
  int callback(
    int numMsg,
    Pointer<Pointer<_PamMessage>> msg,
    Pointer<Pointer<_PamResponse>> resp,
    Pointer<Void> appdata,
  ) {
    if (numMsg <= 0) {
      resp.value = nullptr;
      return _pamSuccess;
    }
    final responses = calloc<_PamResponse>(numMsg);
    final allocated = <Pointer<Utf8>>[];
    try {
      for (var index = 0; index < numMsg; index++) {
        final message = msg[index].ref;
        final style = pamPromptStyleFromCode(message.msgStyle);
        final text = message.msg == nullptr ? '' : message.msg.toDartString();
        messages.add(PamMessageInfo(style: style, text: text));
        final entry = (responses + index).ref;
        entry.respRetcode = 0;

        switch (style) {
          case PamPromptStyle.textInfo:
          case PamPromptStyle.error:
            replyPort.send({
              'type': 'message',
              'style': style.name,
              'text': text,
            });
            entry.resp = nullptr;
          case PamPromptStyle.echoOff:
          case PamPromptStyle.echoOn:
            replyPort.send({
              'type': 'prompt',
              'style': style.name,
              'text': text,
            });
            final answer = PamPipe.readResponse(readFd);
            if (answer == null) {
              _freeResponses(allocated, responses);
              resp.value = nullptr;
              return _pamConvErr;
            }
            final pointer = answer.toNativeUtf8(allocator: malloc);
            allocated.add(pointer);
            entry.resp = pointer;
          case PamPromptStyle.binary:
          case PamPromptStyle.unknown:
            _freeResponses(allocated, responses);
            resp.value = nullptr;
            return _pamConvErr;
        }
      }
      resp.value = responses;
      return _pamSuccess;
    } catch (_) {
      _freeResponses(allocated, responses);
      resp.value = nullptr;
      return _pamConvErr;
    }
  }
}

void _freeResponses(
  List<Pointer<Utf8>> allocated,
  Pointer<_PamResponse> responses,
) {
  for (final pointer in allocated) {
    malloc.free(pointer);
  }
  calloc.free(responses);
}

class PamBindings {
  PamBindings({DynamicLibrary? library}) : _library = library ?? _openLibrary();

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
      return DynamicLibrary.open('libpam.so.0');
    } catch (_) {
      try {
        return DynamicLibrary.open('libpam.so');
      } catch (error) {
        throw PamLibraryException('libpam is not installed ($error)');
      }
    }
  }

  late final _PamStartDart _pamStart =
      _library.lookupFunction<_PamStartNative, _PamStartDart>('pam_start');

  late final _PamEndDart _pamEnd =
      _library.lookupFunction<_PamEndNative, _PamEndDart>('pam_end');

  late final _PamAuthenticateDart _pamAuthenticate =
      _library.lookupFunction<_PamAuthenticateNative, _PamAuthenticateDart>(
    'pam_authenticate',
  );

  late final _PamAcctMgmtDart _pamAcctMgmt =
      _library.lookupFunction<_PamAcctMgmtNative, _PamAcctMgmtDart>(
    'pam_acct_mgmt',
  );

  late final _PamChauthtokDart _pamChauthtok =
      _library.lookupFunction<_PamChauthtokNative, _PamChauthtokDart>(
    'pam_chauthtok',
  );

  late final _PamSetCredDart _pamSetCred =
      _library.lookupFunction<_PamSetCredNative, _PamSetCredDart>(
    'pam_setcred',
  );

  late final _PamOpenSessionDart _pamOpenSession =
      _library.lookupFunction<_PamOpenSessionNative, _PamOpenSessionDart>(
    'pam_open_session',
  );

  late final _PamCloseSessionDart _pamCloseSession =
      _library.lookupFunction<_PamCloseSessionNative, _PamCloseSessionDart>(
    'pam_close_session',
  );

  late final _PamSetItemDart _pamSetItem =
      _library.lookupFunction<_PamSetItemNative, _PamSetItemDart>(
    'pam_set_item',
  );

  late final _PamGetItemDart _pamGetItem =
      _library.lookupFunction<_PamGetItemNative, _PamGetItemDart>(
    'pam_get_item',
  );

  late final _PamStrerrorDart _pamStrerror =
      _library.lookupFunction<_PamStrerrorNative, _PamStrerrorDart>(
    'pam_strerror',
  );

  PamHandle start({
    required String serviceName,
    required String username,
    required PamConversationHandler conversation,
  }) {
    final callable = NativeCallable<_PamConvNative>.isolateLocal(
      conversation.callback,
      exceptionalReturn: _pamConvErr,
    );
    final conv = calloc<_PamConv>();
    final handlePointer = calloc<Pointer<Void>>();
    Pointer<Utf8> service = nullptr;
    Pointer<Utf8> user = nullptr;
    var success = false;
    try {
      conv.ref.conv = callable.nativeFunction;
      conv.ref.appdataPtr = nullptr;
      service = serviceName.toNativeUtf8();
      user = username.toNativeUtf8();
      final code = _pamStart(service, user, conv, handlePointer);
      if (code != _pamSuccess) {
        final handle = handlePointer.value;
        if (handle != nullptr) _pamEnd(handle, code);
        throw PamException(code, messageFor(code));
      }
      final handle = handlePointer.value;
      if (handle == nullptr) {
        throw const PamException(_pamSuccess, 'PAM returned a null handle');
      }
      success = true;
      return PamHandle._(this, handle, callable, conv);
    } finally {
      if (!success) {
        callable.close();
        calloc.free(conv);
      }
      if (service != nullptr) malloc.free(service);
      if (user != nullptr) malloc.free(user);
      calloc.free(handlePointer);
    }
  }

  String messageFor(int code) {
    final pointer = _pamStrerror(nullptr, code);
    if (pointer == nullptr) return 'PAM error $code';
    return pointer.toDartString();
  }

  String messageForHandle(Pointer<Void> handle, int code) {
    final pointer = _pamStrerror(handle, code);
    if (pointer == nullptr) return 'PAM error $code';
    return pointer.toDartString();
  }
}

class PamHandle {
  PamHandle._(
    this._bindings,
    this._handle,
    this._callable,
    this._conv,
  );

  final PamBindings _bindings;
  final Pointer<Void> _handle;
  final NativeCallable<_PamConvNative> _callable;
  final Pointer<_PamConv> _conv;
  bool _ended = false;

  int authenticate() => _bindings._pamAuthenticate(_handle, 0);

  int acctMgmt() => _bindings._pamAcctMgmt(_handle, 0);

  int chauthtok({int flags = 0}) => _bindings._pamChauthtok(_handle, flags);

  int setCred(int flags) => _bindings._pamSetCred(_handle, flags);

  int openSession() => _bindings._pamOpenSession(_handle, 0);

  int closeSession() => _bindings._pamCloseSession(_handle, 0);

  int setStringItem(PamItemType itemType, String value) {
    final native = value.toNativeUtf8();
    try {
      return _bindings._pamSetItem(_handle, itemType.code, native.cast());
    } finally {
      malloc.free(native);
    }
  }

  String? getStringItem(PamItemType itemType) {
    final pointer = calloc<Pointer<Void>>();
    try {
      final code = _bindings._pamGetItem(_handle, itemType.code, pointer);
      if (code != _pamSuccess || pointer.value == nullptr) return null;
      return pointer.value.cast<Utf8>().toDartString();
    } finally {
      calloc.free(pointer);
    }
  }

  String message(int code) => _bindings.messageForHandle(_handle, code);

  int end(int status) {
    if (_ended) return 0;
    _ended = true;
    final result = _bindings._pamEnd(_handle, status);
    _callable.close();
    calloc.free(_conv);
    return result;
  }
}
