int toUtcEpochMs(DateTime timestamp) =>
    timestamp.toUtc().millisecondsSinceEpoch;

DateTime fromUtcEpochMs(int epochMs) =>
    DateTime.fromMillisecondsSinceEpoch(epochMs, isUtc: true);
