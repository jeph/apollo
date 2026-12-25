enum AppEnvironment {
  dev,
  prod;

  static AppEnvironment fromFlavor(String? flavor) => switch (flavor) {
    'dev' => AppEnvironment.dev,
    'prod' => AppEnvironment.prod,
    _ => throw FormatException(
      'Unsupported app flavor "$flavor". Expected "dev" or "prod".',
    ),
  };
}
