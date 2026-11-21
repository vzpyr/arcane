import 'dart:async';

import 'bridge.dart';

class ActivationTokenDone {
  final int tokenId;
  final String token;

  const ActivationTokenDone({required this.tokenId, required this.token});
}

class ActivationToken {
  final int tokenId;

  const ActivationToken(this.tokenId);

  Future<void> setSerial(int serial) =>
      ShellBridge.instance.activationTokenSetSerial(tokenId, serial);

  Future<void> setAppId(String appId) =>
      ShellBridge.instance.activationTokenSetAppId(tokenId, appId);

  Future<void> setSurface(int viewId) =>
      ShellBridge.instance.activationTokenSetSurface(tokenId, viewId);

  Future<void> commit() => ShellBridge.instance.activationTokenCommit(tokenId);

  Future<void> destroy() =>
      ShellBridge.instance.activationTokenDestroy(tokenId);

  Stream<String> get onDone => ShellBridge.instance
      .onEventNamed('activationToken.done')
      .where((event) => (event.data?['tokenId'] as num?)?.toInt() == tokenId)
      .map((event) => event.data?['token'] as String? ?? '');
}

class Activation {
  static final Activation instance = Activation._();

  Activation._();

  Future<ActivationToken> createToken() async {
    final id = await ShellBridge.instance.createActivationToken();
    return ActivationToken(id);
  }

  Future<void> activate(int viewId, String token) =>
      ShellBridge.instance.activateSurface(viewId, token);

  Stream<ActivationTokenDone> get onTokenDone =>
      ShellBridge.instance.onEventNamed('activationToken.done').map((event) {
        final data = event.data ?? const <String, dynamic>{};
        return ActivationTokenDone(
          tokenId: (data['tokenId'] as num?)?.toInt() ?? 0,
          token: data['token'] as String? ?? '',
        );
      });
}
