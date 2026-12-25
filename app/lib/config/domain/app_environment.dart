enum AppEnvironment {
  dev,
  prod;

  static AppEnvironment fromFlavor(
    String? flavor, {
    required bool isReleaseMode,
  }) => switch (flavor) {
    null => isReleaseMode ? AppEnvironment.prod : AppEnvironment.dev,
    'dev' => AppEnvironment.dev,
    'prod' => AppEnvironment.prod,
    _ => throw FormatException(
      'Unsupported app flavor "$flavor". Expected "dev" or "prod".',
    ),
  };
}
