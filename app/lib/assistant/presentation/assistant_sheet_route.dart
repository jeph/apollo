import 'dart:async';

import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_sheet_with_notices.dart';
import 'package:apollo/assistant/presentation/assistant_surface.dart';
import 'package:apollo/shared/page_insets.dart';
import 'package:flutter/widgets.dart';

/// The sheet over whatever page is open in Apollo, which stays in sight.
final class AssistantSheetRoute({
  required final AssistantController _controller,
  required final AssistantSurface _surface,
}) extends PopupRoute<void> {
  Route<dynamic>? _below;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => false;

  @override
  String? get barrierLabel => null;

  // The sheet slides in and out by itself.
  @override
  Duration get transitionDuration => Duration.zero;

  @override
  void didChangePrevious(Route<dynamic>? previousRoute) {
    super.didChangePrevious(previousRoute);
    _below = previousRoute;
  }

  Future<void> _openApp() async {
    await _surface.openApp();
    if (!isActive) return;
    while (!(_below?.isFirst ?? true)) {
      navigator!.removeRouteBelow(this);
    }
  }

  /// Once the sheet is closed, it slides out first unless nobody would see it.
  void leave() {
    if (isActive && !_controller.isInApp) navigator!.removeRoute(this);
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => MediaQuery(
    data: PageInsets.of(context),
    child: Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: 'Assistant',
      child: _buildSheet(),
    ),
  );

  Widget _buildSheet() => ListenableBuilder(
    listenable: _controller,
    builder: (_, _) => AssistantSheetWithNotices(
      controller: _controller,
      chat: _controller.isInApp ? _surface.chat : null,
      onOpenApp: () => unawaited(_openApp()),
      onLeft: leave,
    ),
  );
}
