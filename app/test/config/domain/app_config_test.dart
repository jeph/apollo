import 'package:apollo/config/domain/app_config.dart';
import 'package:apollo/config/domain/app_environment.dart';
import 'package:apollo/config/domain/log_level.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppEnvironment', () {
    test('should parse explicit dev and prod flavor names', () {
      expect(
        AppEnvironment.fromFlavor('dev', isReleaseMode: true),
        AppEnvironment.dev,
      );
      expect(
        AppEnvironment.fromFlavor('prod', isReleaseMode: false),
        AppEnvironment.prod,
      );
    });

    test('should default to dev when flavor is absent in non-release mode', () {
      expect(
        AppEnvironment.fromFlavor(null, isReleaseMode: false),
        AppEnvironment.dev,
      );
      expect(
        AppEnvironment.fromFlavor('', isReleaseMode: false),
        AppEnvironment.dev,
      );
    });

    test('should default to prod when flavor is absent in release mode', () {
      expect(
        AppEnvironment.fromFlavor(null, isReleaseMode: true),
        AppEnvironment.prod,
      );
      expect(
        AppEnvironment.fromFlavor('', isReleaseMode: true),
        AppEnvironment.prod,
      );
    });

    test('should reject unknown or improperly cased flavor names', () {
      expect(
        () => AppEnvironment.fromFlavor('staging', isReleaseMode: false),
        throwsFormatException,
      );
      expect(
        () => AppEnvironment.fromFlavor('DEV', isReleaseMode: false),
        throwsFormatException,
      );
      expect(
        () => AppEnvironment.fromFlavor(' dev ', isReleaseMode: false),
        throwsFormatException,
      );
    });
  });

  group('AppConfig', () {
    test(
      'should configure verbose logging and cleartext relay in dev debug',
      () {
        const expected = AppConfig(
          environment: AppEnvironment.dev,
          appName: 'Apollo Dev',
          appId: 'io.jeph.apollo.dev',
          minimumLogLevel: LogLevel.debug,
          allowCleartextRelay: true,
          showDebugBanner: true,
          hasLiveMode: true,
        );

        final actual = AppConfig.forEnvironment(
          AppEnvironment.dev,
          isReleaseMode: false,
        );

        expect(actual, expected);
        expect(actual.isDev, isTrue);
        expect(actual.isProd, isFalse);
      },
    );

    test('should disable cleartext relay and debug banner in dev release', () {
      const expected = AppConfig(
        environment: AppEnvironment.dev,
        appName: 'Apollo Dev',
        appId: 'io.jeph.apollo.dev',
        minimumLogLevel: LogLevel.debug,
        allowCleartextRelay: false,
        showDebugBanner: false,
        hasLiveMode: false,
      );

      final actual = AppConfig.forEnvironment(
        AppEnvironment.dev,
        isReleaseMode: true,
      );

      expect(actual, expected);
    });

    test('should configure warning logging and strict security in prod', () {
      const expected = AppConfig(
        environment: AppEnvironment.prod,
        appName: 'Apollo',
        appId: 'io.jeph.apollo',
        minimumLogLevel: LogLevel.warning,
        allowCleartextRelay: false,
        showDebugBanner: false,
        hasLiveMode: false,
      );

      final actualDebug = AppConfig.forEnvironment(
        AppEnvironment.prod,
        isReleaseMode: false,
      );
      final actualRelease = AppConfig.forEnvironment(
        AppEnvironment.prod,
        isReleaseMode: true,
      );

      expect(actualDebug, expected);
      expect(actualRelease, expected);
      expect(actualRelease.isProd, isTrue);
      expect(actualRelease.isDev, isFalse);
    });
  });
}
