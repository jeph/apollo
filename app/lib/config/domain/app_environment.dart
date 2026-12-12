enum AppEnvironment {
  dev,
  prod;

  static AppEnvironment fromFlavor(
    String? flavor, {
    required bool isReleaseMode,
  }) {
    if (flavor == null || flavor.isEmpty) {
      return isReleaseMode ? AppEnvironment.prod : AppEnvironment.dev;
    }

    return switch (flavor) {
      'dev' => AppEnvironment.dev,
      'prod' => AppEnvironment.prod,
      _ => throw FormatException(
        'Unsupported app flavor "$flavor". Expected "dev" or "prod".',
      ),
    };
  }
}
