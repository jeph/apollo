import 'package:apollo/app.dart';
import 'package:apollo/config/domain/app_config.dart';
import 'package:apollo/config/domain/app_environment.dart';
import 'package:apollo/home/domain/app_info.dart';
import 'package:apollo/home/domain/app_info_repository.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeAppInfoRepository implements AppInfoRepository {
  const new(this._appInfo);

  final AppInfo _appInfo;

  @override
  AppInfo load() => _appInfo;
}

void main() {
  group('ApolloApp', () {
    testWidgets('should display title, message, and debug banner in dev', (
      tester,
    ) async {
      final config = AppConfig.forEnvironment(
        AppEnvironment.dev,
        isReleaseMode: false,
      );
      const repository = _FakeAppInfoRepository(
        AppInfo(title: 'Apollo Dev', message: 'Ready'),
      );

      await tester.pumpWidget(
        ApolloApp(config: config, appInfoRepository: repository),
      );

      expect(find.text('Apollo Dev'), findsOneWidget);
      expect(find.text('Ready'), findsOneWidget);
      expect(find.byType(CheckedModeBanner), findsOneWidget);
    });

    testWidgets('should hide debug banner in prod configuration', (
      tester,
    ) async {
      final config = AppConfig.forEnvironment(
        AppEnvironment.prod,
        isReleaseMode: true,
      );
      const repository = _FakeAppInfoRepository(
        AppInfo(title: 'Apollo', message: 'Ready'),
      );

      await tester.pumpWidget(
        ApolloApp(config: config, appInfoRepository: repository),
      );

      expect(find.text('Apollo'), findsOneWidget);
      expect(find.byType(CheckedModeBanner), findsNothing);
    });
  });
}
