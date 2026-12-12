import 'package:apollo/app.dart';
import 'package:apollo/appearance/data/shared_preferences_appearance_repository.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/config/data/developer_log_sink.dart';
import 'package:apollo/config/domain/app_config.dart';
import 'package:apollo/config/domain/app_environment.dart';
import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/home/data/static_app_info_repository.dart';
import 'package:apollo/home/domain/app_info.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final environment = AppEnvironment.fromFlavor(
    appFlavor,
    isReleaseMode: kReleaseMode,
  );
  final config = AppConfig.forEnvironment(
    environment,
    isReleaseMode: kReleaseMode,
  );
  FilteringAppLogger(
      minimumLevel: config.minimumLogLevel,
      sink: const DeveloperLogSink(),
    )
    ..info(
      'Starting ${config.appName} (${config.appId}) '
      'in ${config.environment.name} environment',
      tag: 'bootstrap',
    )
    ..debug(
      'Debug logging enabled (cleartextRelay=${config.allowCleartextRelay})',
      tag: 'bootstrap',
    );

  final appearanceController = AppearanceController(
    repository: SharedPreferencesAppearanceRepository(
      preferences: SharedPreferencesAsync(),
    ),
  );
  await appearanceController.load();

  final repository = StaticAppInfoRepository(
    appInfo: AppInfo(title: config.appName, message: 'Hello, Apollo!'),
  );
  runApp(
    ApolloApp(
      config: config,
      appInfoRepository: repository,
      appearanceController: appearanceController,
    ),
  );
}
