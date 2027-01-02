import 'dart:async';

import 'package:apollo/appearance/presentation/ambient_animation.dart';
import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/domain/sheet_place.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_sheet.dart';
import 'package:apollo/assistant/presentation/assistant_surface.dart';
import 'package:apollo/assistant/presentation/living_bubble.dart';
import 'package:apollo/chat/presentation/attachments/attachment_drop_target.dart';
import 'package:apollo/desktop/domain/file_drag.dart';
import 'package:apollo/desktop/domain/floating_window.dart';
import 'package:apollo/desktop/presentation/window_state.dart';
import 'package:apollo/notifications/presentation/notice_host.dart';
import 'package:apollo/shared/window_cover.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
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
  required final Stream<FileDrag> fileDrags,
  required final BubblePictures bubble,
  super.key,
}) extends StatefulWidget {
  @override
  State<AssistantWindow> createState() => _AssistantWindowState();
}

class _AssistantWindowState()
    extends State<AssistantWindow>
    with WidgetsBindingObserver, WindowStateObserver {
  late final WindowCover _cover = WindowCover()..addListener(_reportClickable);
  late final _pages = _Pages(_cover);
  Rect _sheet = Rect.zero;
  bool _wasOpen = false;

  void _follow(Rect sheet) {
    _sheet = sheet;
    _reportClickable();
  }

  /// The user may come back from the system's settings.
  @override
  void didChangeWindowState(AppLifecycleState state) {
    if (state == .resumed) unawaited(widget.controller.checkScreenAccess());
  }

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_passOnEscape);
  }

  /// Flutter uses up an Esc for the label under the mouse.
  KeyEventResult _passOnEscape(KeyEvent event) {
    final focused = FocusManager.instance.primaryFocus;
    final focusedContext = focused?.context;
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape ||
        focusedContext == null ||
        View.maybeOf(focusedContext) != View.of(context) ||
        !Tooltip.dismissAllToolTips()) {
      return KeyEventResult.ignored;
    }
    for (final node in [focused!, ...focused.ancestors]) {
      if (node.onKeyEvent?.call(node, event) == KeyEventResult.handled) break;
    }
    return KeyEventResult.handled;
  }

  @override
  void deactivate() {
    _cover.removeListener(_reportClickable);
    super.deactivate();
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_passOnEscape);
    _cover.dispose();
    super.dispose();
  }

  // Menus and dialogs can be anywhere in the window.
  void _reportClickable() {
    final area = _cover.isCovered
        ? Offset.zero & MediaQuery.sizeOf(context)
        : _sheet;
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
          child: WindowCoverScope(
            cover: _cover,
            child: FileDragScope(
              drags: widget.fileDrags,
              // A click beside the text field doesn't stop the typing.
              child: TextFieldTapRegion(child: child),
            ),
          ),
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
    return Stack(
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
          bubble: widget.bubble,
          fillsScreen: false,
        ),
      ],
    );
  }
}

/// The pages above the first one cover the window.
final class _Pages(final WindowCover _cover) extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) _cover.add(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _cover.remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _cover.remove(route);
}
