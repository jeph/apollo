import 'package:apollo/assistant/domain/pip_hat.dart';

/// How Pip changes hats by itself. `every` is zero to change once for every use
/// of the assistant, and null to keep the chosen hat. It knows the hats that
/// are `leftOut` rather than the others, so new ones join by themselves.
typedef PipHatRotation = ({Duration? every, Set<PipHat> leftOut});

const PipHatRotation defaultPipHatRotation = (every: null, leftOut: {});

const List<Duration> pipHatIntervals = [
  Duration.zero,
  Duration(minutes: 10),
  Duration(minutes: 30),
  Duration(hours: 1),
  Duration(hours: 6),
  Duration(days: 1),
  Duration(days: 7),
];

final Set<PipHat> allPipHats = {
  for (final hat in PipHat.values)
    if (hat != PipHat.none) hat,
};
