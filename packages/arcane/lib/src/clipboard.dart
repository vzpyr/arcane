import 'dart:async';
import 'bridge.dart';

class GlobalClipboard {
  static final GlobalClipboard instance = GlobalClipboard._();

  GlobalClipboard._();

  Stream<List<String>> get onClipboardChanged =>
      ShellBridge.instance.onClipboardChanged;

  Future<String?> readText() {
    return ShellBridge.instance.getGlobalClipboardText();
  }

  Future<void> writeText(String text) {
    return ShellBridge.instance.setGlobalClipboardText(text);
  }
}
