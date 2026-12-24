import 'package:apollo/config/domain/app_environment.dart';
import 'package:apollo/config/domain/log_level.dart';
import 'package:meta/meta.dart';

@immutable
final class AppConfig {
  const new({
    required this.environment,
    required this.appName,
    required this.appId,
    required this.minimumLogLevel,
    required this.allowCleartextRelay,
    required this.showDebugBanner,
    required this.hasLiveMode,
  });

  factory forEnvironment(
    AppEnvironment environment, {
    required bool isReleaseMode,
  }) {
    return switch (environment) {
      AppEnvironment.dev => AppConfig(
        environment: AppEnvironment.dev,
        appName: 'Apollo Dev',
        appId: 'io.jeph.apollo.dev',
        minimumLogLevel: LogLevel.debug,
        allowCleartextRelay: !isReleaseMode,
        showDebugBanner: !isReleaseMode,
        hasLiveMode: !isReleaseMode,
      ),
      AppEnvironment.prod => const AppConfig(
        environment: AppEnvironment.prod,
        appName: 'Apollo',
        appId: 'io.jeph.apollo',
        minimumLogLevel: LogLevel.warning,
        allowCleartextRelay: false,
        showDebugBanner: false,
        hasLiveMode: false,
      ),
    };
  }

  final AppEnvironment environment;
  final String appName;
  final String appId;
  final LogLevel minimumLogLevel;
  final bool allowCleartextRelay;
  final bool showDebugBanner;

  /// Live mode can be tried in development, but isn't finished.
  final bool hasLiveMode;

  bool get isDev => environment == AppEnvironment.dev;
  bool get isProd => environment == AppEnvironment.prod;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppConfig &&
          other.environment == environment &&
          other.appName == appName &&
          other.appId == appId &&
          other.minimumLogLevel == minimumLogLevel &&
          other.allowCleartextRelay == allowCleartextRelay &&
          other.showDebugBanner == showDebugBanner &&
          other.hasLiveMode == hasLiveMode;

  @override
  int get hashCode => Object.hash(
    environment,
    appName,
    appId,
    minimumLogLevel,
    allowCleartextRelay,
    showDebugBanner,
    hasLiveMode,
  );

  @override
  String toString() =>
      'AppConfig(environment: $environment, appName: $appName, appId: $appId, '
      'minimumLogLevel: $minimumLogLevel, '
      'allowCleartextRelay: $allowCleartextRelay, '
      'showDebugBanner: $showDebugBanner, '
      'hasLiveMode: $hasLiveMode)';
}
