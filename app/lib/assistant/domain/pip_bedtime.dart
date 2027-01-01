/// How long Pip is awake at rest, and after that sleepy, before it falls
/// asleep. What is null never ends.
typedef PipBedtime = ({Duration? awake, Duration? sleepy});

/// `Bedtime`, which sends Pip to sleep, has the same defaults.
const PipBedtime defaultPipBedtime = (
  awake: Duration(minutes: 3),
  sleepy: Duration(minutes: 5),
);
