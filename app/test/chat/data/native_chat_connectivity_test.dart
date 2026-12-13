import 'package:apollo/chat/data/native_chat_connectivity.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Native chat connectivity', () {
    test('should pause only on explicit absence of interfaces', () {
      expect(networkFromInterfaces([]), ChatNetwork.unknown);
      expect(
        networkFromInterfaces([ConnectivityResult.none]),
        ChatNetwork.offline,
      );
      expect(
        networkFromInterfaces([ConnectivityResult.other]),
        isNot(ChatNetwork.offline),
      );
    });

    test(
      'should distinguish handoffs from reordered and repeated interfaces',
      () {
        const wifi = ConnectivityResult.wifi;
        const mobile = ConnectivityResult.mobile;
        expect(
          networkFromInterfaces([mobile, wifi, wifi]),
          networkFromInterfaces([wifi, mobile]),
        );
        expect(
          networkFromInterfaces([mobile]),
          isNot(networkFromInterfaces([wifi])),
        );
      },
    );
  });
}
