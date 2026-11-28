import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

typedef _MallocNative = Pointer<Void> Function(Size size);
typedef _MallocDart = Pointer<Void> Function(int size);
typedef _FreeNative = Void Function(Pointer<Void> pointer);
typedef _FreeDart = void Function(Pointer<Void> pointer);
typedef _Statvfs64Native = Int32 Function(
  Pointer<Uint8> path,
  Pointer<Uint64> buffer,
);
typedef _Statvfs64Dart = int Function(
  Pointer<Uint8> path,
  Pointer<Uint64> buffer,
);

class FileSystemStats {
  const FileSystemStats({
    required this.totalBytes,
    required this.usedBytes,
    required this.availableBytes,
  });

  final int totalBytes;
  final int usedBytes;
  final int availableBytes;
}

class LibcFileSystemStats {
  LibcFileSystemStats._();

  static const int _statvfs64WordCount = 32;

  static final _MallocDart? _malloc = _lookupMalloc();
  static final _FreeDart? _free = _lookupFree();
  static final _Statvfs64Dart? _statvfs = _lookupStatvfs();

  static DynamicLibrary? _openLibc() {
    if (!Platform.isLinux || sizeOf<IntPtr>() != 8) return null;
    try {
      return DynamicLibrary.open('libc.so.6');
    } on ArgumentError {
      try {
        return DynamicLibrary.process();
      } on ArgumentError {
        return null;
      }
    }
  }

  static final DynamicLibrary? _libc = _openLibc();

  static _MallocDart? _lookupMalloc() {
    try {
      return _libc?.lookupFunction<_MallocNative, _MallocDart>('malloc');
    } on ArgumentError {
      return null;
    }
  }

  static _FreeDart? _lookupFree() {
    try {
      return _libc?.lookupFunction<_FreeNative, _FreeDart>('free');
    } on ArgumentError {
      return null;
    }
  }

  static _Statvfs64Dart? _lookupStatvfs() {
    try {
      return _libc?.lookupFunction<_Statvfs64Native, _Statvfs64Dart>(
        'statvfs64',
      );
    } on ArgumentError {
      try {
        return _libc?.lookupFunction<_Statvfs64Native, _Statvfs64Dart>(
          'statvfs',
        );
      } on ArgumentError {
        return null;
      }
    }
  }

  static FileSystemStats? query(String mountPoint) {
    final malloc = _malloc;
    final free = _free;
    final statvfs = _statvfs;
    if (malloc == null || free == null || statvfs == null) return null;

    final pathBytes = utf8.encode(mountPoint);
    final pathPointer = malloc(pathBytes.length + 1).cast<Uint8>();
    final bufferPointer = malloc(
      _statvfs64WordCount * sizeOf<Uint64>(),
    ).cast<Uint64>();
    if (pathPointer == nullptr || bufferPointer == nullptr) {
      if (pathPointer != nullptr) free(pathPointer.cast<Void>());
      if (bufferPointer != nullptr) free(bufferPointer.cast<Void>());
      return null;
    }

    try {
      final pathView = pathPointer.asTypedList(pathBytes.length + 1);
      pathView.setRange(0, pathBytes.length, pathBytes);
      pathView[pathBytes.length] = 0;

      if (statvfs(pathPointer, bufferPointer) != 0) return null;

      final fields = bufferPointer.asTypedList(_statvfs64WordCount);
      final blockSize = fields[0];
      final fragmentSize = fields[1];
      final blocks = fields[2];
      final freeBlocks = fields[3];
      final availableBlocks = fields[4];
      final unit = fragmentSize > 0 ? fragmentSize : blockSize;
      if (unit <= 0 || blocks <= 0) return null;

      final totalBytes = blocks * unit;
      final usedBlocks = blocks >= freeBlocks ? blocks - freeBlocks : 0;
      return FileSystemStats(
        totalBytes: totalBytes,
        usedBytes: usedBlocks * unit,
        availableBytes: availableBlocks * unit,
      );
    } finally {
      free(pathPointer.cast<Void>());
      free(bufferPointer.cast<Void>());
    }
  }
}
