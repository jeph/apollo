import 'dart:async';

import 'package:apollo/appearance/presentation/ambient_animation.dart';
import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/domain/sheet_place.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_sheet.dart';
import 'package:apollo/assistant/presentation/assistant_surface.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:apollo/notifications/presentation/notice_host.dart';
import 'package:apollo/shared/keyboard.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// The sheet in a window of its own, over other apps.
class const AssistantWindow({
  required final AssistantController controller,
  required final AssistantSurface surface,
  required final AppearanceController appearance,
  required final ValueListenable<SheetPlace?> place,

  /// Where the window takes clicks. Everywhere else they reach what is behind.
  required final ValueChanged<ClickableBox> onMoved,

  /// The sheet has slid out after it closed.
  required final VoidCallback onLeft,
  super.key,
}) extends StatefulWidget {
  @override
  State<AssistantWindow> createState() => _AssistantWindowState();
}

class _AssistantWindowState() extends State<AssistantWindow> {
  late final _pages = _Pages(_cover);
  Rect _sheet = Rect.zero;
  bool _isCovered = false;
  bool _wasOpen = false;

  void _follow(Rect sheet) {
    _sheet = sheet;
    _reportClickable();
  }

  // Menus and dialogs can be anywhere in the window.
  void _cover({required bool covered}) {
    _isCovered = covered;
    _reportClickable();
  }

  void _reportClickable() {
    final area = _isCovered ? Offset.zero & MediaQuery.sizeOf(context) : _sheet;
    widget.onMoved(
      ClickableBox(
        left: area.left,
        top: area.top,
        width: area.width,
        height: area.height,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.appearance,
    builder: (_, _) => AmbientScope(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ApolloTheme.light(),
        darkTheme: ApolloTheme.dark(),
        themeMode: toFlutterThemeMode(widget.appearance.mode),
        navigatorObservers: [_pages],
        builder: (context, child) => MediaQuery(
          data: _withInsets(MediaQuery.of(context)),
          child: child!,
        ),
        home: ListenableBuilder(
          listenable: widget.controller,
          builder: (_, _) => _buildSheet(),
        ),
      ),
    ),
  );

  MediaQueryData _withInsets(MediaQueryData media) {
    final insets = widget.place.value?.insets;
    if (insets == null) return media;
    final padding = EdgeInsets.fromLTRB(
      insets.side,
      insets.top,
      insets.side,
      insets.bottom,
    );
    return media.copyWith(padding: padding, viewPadding: padding);
  }

  Widget _buildSheet() {
    final controller = widget.controller;
    final chat = widget.surface.chat;
    _wasOpen = _wasOpen || chat != null;
    if (!_wasOpen) return const SizedBox.shrink();
    return KeyboardShortcuts(
      bindings: {backShortcut: () => unawaited(controller.close())},
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (chat != null)
            NoticeHost(
              key: ObjectKey(chat),
              controller: chat,
              showBanners: false,
              child: const SizedBox.shrink(),
            ),
          AssistantSheet(
            key: ValueKey(controller.openings),
            controller: controller,
            onOpenApp: widget.surface.openApp,
            onMoved: _follow,
            isLeaving: chat == null,
            onLeft: widget.onLeft,
          ),
        ],
      ),
    );
  }
}

/// Tells whether there is a page above the first one.
final class _Pages(final void Function({required bool covered}) _onChanged)
    extends NavigatorObserver {
  final _above = <Route<dynamic>>{};

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute == null) return;
    _above.add(route);
    _onChanged(covered: true);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _leave(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _leave(route);

  void _leave(Route<dynamic> route) {
    if (_above.remove(route)) _onChanged(covered: _above.isNotEmpty);
  }
}
