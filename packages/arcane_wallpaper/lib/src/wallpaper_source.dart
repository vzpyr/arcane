import 'dart:io';

import 'package:flutter/widgets.dart';

ImageProvider wallpaperImageProvider(String source) {
  if (source.startsWith('http://') || source.startsWith('https://')) {
    return NetworkImage(source);
  }
  if (source.startsWith('asset:')) {
    return AssetImage(source.substring(6));
  }
  if (source.startsWith('file://')) {
    return FileImage(File.fromUri(Uri.parse(source)));
  }
  return FileImage(File(source));
}

Future<bool> wallpaperSourceAvailable(
  String source, {
  Set<String>? bundledAssets,
}) async {
  if (source.startsWith('asset:')) {
    final asset = source.substring(6);
    if (bundledAssets == null) return true;
    return bundledAssets.contains(asset);
  }
  if (source.startsWith('http://') || source.startsWith('https://')) {
    return true;
  }
  final path = source.startsWith('file://')
      ? File.fromUri(Uri.parse(source)).path
      : source;
  try {
    return await File(path).exists();
  } on FileSystemException {
    return false;
  }
}
