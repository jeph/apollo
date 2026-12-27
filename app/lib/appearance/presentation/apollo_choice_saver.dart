import 'dart:async';

import 'package:flutter/widgets.dart';

typedef ApolloChoiceBuilder<T> = Widget Function(
  BuildContext context, {
  required bool Function(T value) isSelected,
  required bool Function(T value) hasFailed,
  required void Function(T value) choose,
});

/// Saves a choice at once, and keeps the old one when that fails.
class const ApolloChoiceSaver<T>({
  required final T selected,
  required final Future<void> Function(T value) onSelected,
  required final ApolloChoiceBuilder<T> builder,
  super.key,
}) extends StatefulWidget {
  @override
  State<ApolloChoiceSaver<T>> createState() => _ApolloChoiceSaverState<T>();
}

class _ApolloChoiceSaverState<T>() extends State<ApolloChoiceSaver<T>> {
  late T _selected = widget.selected;
  ({T value})? _unsaved;

  Future<void> _choose(T value) async {
    var failed = false;
    try {
      await widget.onSelected(value);
    } on Exception {
      failed = true;
    }
    if (!mounted) return;
    setState(() {
      _unsaved = failed ? (value: value) : null;
      if (!failed) _selected = value;
    });
  }

  @override
  Widget build(BuildContext context) => widget.builder(
    context,
    isSelected: (value) => value == _selected,
    hasFailed: (value) => _unsaved == (value: value),
    choose: (value) => unawaited(_choose(value)),
  );
}
