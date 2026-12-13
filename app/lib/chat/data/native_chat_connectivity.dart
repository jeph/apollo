import 'dart:async';

import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

final class NativeChatConnectivity implements ChatConnectivity {
  const new(this._connectivity);

  final Connectivity _connectivity;

  @override
  Future<ChatNetwork> check() async {
    try {
      final results = await _connectivity.checkConnectivity().timeout(
        const Duration(seconds: 1),
      );
      return networkFromInterfaces(results);
    } on Exception {
      return ChatNetwork.unknown;
    }
  }

  @override
  Stream<ChatNetwork> get changes =>
      _connectivity.onConnectivityChanged.map(networkFromInterfaces);
}

ChatNetwork networkFromInterfaces(List<ConnectivityResult> results) {
  if (results.isEmpty) return ChatNetwork.unknown;
  var mask = 0;
  for (final result in results) {
    if (result != ConnectivityResult.none) mask |= 1 << result.index;
  }
  return ChatNetwork(mask);
}
