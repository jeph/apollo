import 'package:apollo/app.dart';
import 'package:apollo/home/domain/app_info.dart';
import 'package:apollo/home/domain/app_info_repository.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeAppInfoRepository implements AppInfoRepository {
  const _FakeAppInfoRepository(this._appInfo);

  final AppInfo _appInfo;

  @override
  AppInfo load() => _appInfo;
}

void main() {
  group('ApolloApp', () {
    testWidgets('should display title and message loaded from repository', (
      tester,
    ) async {
      const repository = _FakeAppInfoRepository(
        AppInfo(title: 'Sample', message: 'Ready'),
      );

      await tester.pumpWidget(const ApolloApp(appInfoRepository: repository));

      expect(find.text('Sample'), findsOneWidget);
      expect(find.text('Ready'), findsOneWidget);
    });
  });
}
