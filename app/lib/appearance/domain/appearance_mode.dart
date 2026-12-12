enum AppearanceMode {
  auto('auto'),
  light('light'),
  dark('dark');

  new(this.storageValue);

  final String storageValue;

  static AppearanceMode fromStorageValue(String? raw) {
    return switch (raw) {
      'light' => AppearanceMode.light,
      'dark' => AppearanceMode.dark,
      _ => defaultAppearanceMode,
    };
  }
}

const AppearanceMode defaultAppearanceMode = AppearanceMode.auto;
