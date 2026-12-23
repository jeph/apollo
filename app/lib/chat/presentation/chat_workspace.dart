import 'dart:ui' as ui;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/chat/presentation/chat_header_icons.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:material_ui/material_ui.dart';

class ChatMenuButton extends StatelessWidget {
  const new({required this.onPressed, super.key});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final sidebar = SidebarLayout.maybeOf(context);
    if (sidebar?.open == true) return const SizedBox(width: 40);
    return ApolloRoundIconButton(
      tooltip: sidebar?.open == null ? 'Conversations' : 'Expand sidebar',
      onPressed: onPressed,
      icon: const ChatHeaderIcon.menu(),
    );
  }
}

class SidebarLayout extends InheritedWidget {
  const new({
    required this.open,
    required this.settledPaneWidth,
    required super.child,
    super.key,
  });

  final bool? open;
  final double settledPaneWidth;

  static SidebarLayout? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SidebarLayout>();

  @override
  bool updateShouldNotify(SidebarLayout oldWidget) =>
      open != oldWidget.open || settledPaneWidth != oldWidget.settledPaneWidth;
}

typedef _Frame = ({Rect? hinge, bool overlay, double sidebarWidth});

class ChatWorkspace extends StatelessWidget {
  const new({
    required this.sidebar,
    required this.showSidebar,
    required this.onDismissSidebar,
    required this.child,
    super.key,
  });

  final Widget sidebar;
  final bool showSidebar;
  final VoidCallback onDismissSidebar;
  final Widget child;

  static const sidebarDuration = Duration(milliseconds: 220);
  static const sidebarBreakpoint = 600.0;
  static const columnWidth = 720.0;
  static const _minSidebarWidth = 288.0;
  static const _dividerWidth = 1.0;

  static const splitBreakpoint = 800.0;

  static bool usesPhoneMenu(MediaQueryData media) =>
      !isDesktop && media.size.width < sidebarBreakpoint;

  static Rect? fold(MediaQueryData media) {
    for (final feature in media.displayFeatures) {
      final bounds = feature.bounds;
      if (feature.type != ui.DisplayFeatureType.hinge &&
          !(feature.type == ui.DisplayFeatureType.fold &&
              feature.state == ui.DisplayFeatureState.postureHalfOpened)) {
        continue;
      }
      if (bounds.height >= media.size.height &&
          bounds.left >= 280 &&
          media.size.width - bounds.right >= 300) {
        return bounds;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final phone = usesPhoneMenu(media);
    final frame = _frame(media);
    return SidebarLayout(
      open: phone ? null : showSidebar,
      settledPaneWidth:
          media.size.width - _paneLeft(frame, !phone && showSidebar ? 1 : 0),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: showSidebar ? 1 : 0),
        duration: media.disableAnimations ? Duration.zero : sidebarDuration,
        curve: Curves.easeInOutCubic,
        child: child,
        builder: (context, value, pane) =>
            _layout(context, media, frame, phone ? 0 : value, pane!),
      ),
    );
  }

  static _Frame _frame(MediaQueryData media) {
    final width = media.size.width;
    final hinge = isDesktop || width < sidebarBreakpoint ? null : fold(media);
    return (
      hinge: hinge,
      overlay: isDesktop && width < splitBreakpoint,
      sidebarWidth:
          hinge?.left ??
          (width * 0.34).clamp(_minSidebarWidth, 328.0).clamp(0.0, width),
    );
  }

  static double _paneLeft(_Frame frame, double value) => frame.overlay
      ? 0
      : frame.hinge?.right ?? (frame.sidebarWidth + _dividerWidth) * value;

  Widget _layout(
    BuildContext context,
    MediaQueryData media,
    _Frame frame,
    double value,
    Widget pane,
  ) {
    final size = media.size;
    final (:hinge, :overlay, sidebarWidth: width) = frame;
    final left = _paneLeft(frame, value);
    final content = Rect.fromLTWH(left, 0, size.width - left, size.height);
    final colors = context.apolloColors;
    return ColoredBox(
      color: colors.bg,
      child: Stack(
        children: [
          Positioned.fromRect(
            rect: content,
            child: ExcludeFocus(
              excluding: overlay && showSidebar,
              child: MediaQuery(
                data: media
                    .removeDisplayFeatures(content)
                    .copyWith(size: content.size),
                child: pane,
              ),
            ),
          ),
          if (overlay && value > 0)
            Positioned.fill(
              child: ModalBarrier(
                color: colors.scrim.withValues(alpha: colors.scrim.a * value),
                onDismiss: onDismissSidebar,
                semanticsLabel: 'Close conversations',
              ),
            ),
          if (value > 0)
            Positioned(
              key: const ValueKey('conversations-pane'),
              left: width * (value - 1),
              top: 0,
              bottom: 0,
              width: width,
              child: MediaQuery(
                data: media
                    .removeDisplayFeatures(
                      Rect.fromLTWH(0, 0, width, size.height),
                    )
                    .copyWith(size: Size(width, size.height)),
                child: sidebar,
              ),
            ),
          if (!overlay)
            Positioned(
              left: hinge?.left ?? width * value,
              top: 0,
              bottom: 0,
              width: hinge?.width ?? _dividerWidth * value,
              child: ColoredBox(color: colors.line),
            ),
        ],
      ),
    );
  }
}
