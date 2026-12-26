import 'package:apollo/config/domain/app_environment.dart';
import 'package:apollo/config/domain/log_level.dart';
import 'package:apollo/shared/value_equality.dart';
import 'package:meta/meta.dart';

@immutable
final class const AppConfig({
  required final AppEnvironment environment,
  required final String appName,
  required final String appId,
  required final LogLevel minimumLogLevel,
  required final bool allowCleartextRelay,
  required final bool showDebugBanner,
}) with ValueEquality {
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
      ),
      AppEnvironment.prod => const AppConfig(
        environment: AppEnvironment.prod,
        appName: 'Apollo',
        appId: 'io.jeph.apollo',
        minimumLogLevel: LogLevel.warning,
        allowCleartextRelay: false,
        showDebugBanner: false,
      ),
    };
  }

  bool get isProd => environment == AppEnvironment.prod;

  @override
  List<Object?> get fields => [
    environment,
    appName,
    appId,
    minimumLogLevel,
    allowCleartextRelay,
    showDebugBanner,
  ];
}
