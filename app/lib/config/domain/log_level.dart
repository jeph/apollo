enum LogLevel {
  debug,
  info,
  warning,
  error;

  bool allows(LogLevel messageLevel) => messageLevel.index >= index;
}
