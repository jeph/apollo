import 'dart:async';

import 'package:apollo/desktop/domain/computer_state.dart';
import 'package:flutter/widgets.dart';

/// Lets Flutter's own animations, such as those between pages, end at once
/// while the Mac reduces motion, as Flutter does on phones.
final class MacBinding() extends WidgetsFlutterBinding {
  bool _reducesMotion = false;

  @override
  bool get disableAnimations => super.disableAnimations || _reducesMotion;
}

/// Keeps what is below it still, in all windows, while the computer is set to
/// reduce motion. Flutter itself doesn't ask the Mac about that.
class const ReducedMotion({
  required final ComputerStateSource computer,
  required final Widget child,
  super.key,
}) extends StatefulWidget {
  @override
  State<ReducedMotion> createState() => _ReducedMotionState();
}

class _ReducedMotionState() extends State<ReducedMotion> {
  late final StreamSubscription<ComputerState> _changes;
  bool _reducesMotion = false;

  @override
  void initState() {
    super.initState();
    _changes = widget.computer.changes.listen(_follow);
    unawaited(widget.computer.state().then(_follow));
  }

  @override
  void dispose() {
    unawaited(_changes.cancel());
    super.dispose();
  }

  void _follow(ComputerState computer) {
    if (!mounted || computer.reducesMotion == _reducesMotion) return;
    setState(() => _reducesMotion = computer.reducesMotion);
    if (WidgetsBinding.instance case final MacBinding binding) {
      binding._reducesMotion = _reducesMotion;
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        disableAnimations: media.disableAnimations || _reducesMotion,
      ),
      child: widget.child,
    );
  }
}
