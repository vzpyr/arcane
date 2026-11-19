import 'dart:async';
import 'bridge.dart';

/// Global clipboard manager for reading, writing, and monitoring the
/// system clipboard across the entire Wayland desktop.
class GlobalClipboard {
  static final GlobalClipboard instance = GlobalClipboard._();

  GlobalClipboard._();

  /// Stream of available MIME types emitted whenever the system selection changes.
  Stream<List<String>> get onClipboardChanged =>
      ShellBridge.instance.onClipboardChanged;

  /// Read the current system clipboard contents as a plain text string.
  Future<String?> readText() {
    return ShellBridge.instance.getGlobalClipboardText();
  }

  /// Write a plain text string to the system clipboard across the entire Wayland session.
  Future<void> writeText(String text) {
    return ShellBridge.instance.setGlobalClipboardText(text);
  }
}
