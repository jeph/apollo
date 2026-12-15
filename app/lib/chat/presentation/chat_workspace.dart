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
    final sidebar = context.dependOnInheritedWidgetOfExactType<_Sidebar>();
    if (sidebar?.open == true) return const SizedBox(width: 40);
    return ApolloRoundIconButton(
      tooltip: sidebar?.open == null ? 'Conversations' : 'Expand sidebar',
      onPressed: onPressed,
      icon: const ChatHeaderIcon.menu(),
    );
  }
}

class _Sidebar extends InheritedWidget {
  const new({required this.open, required super.child});

  final bool? open;

  @override
  bool updateShouldNotify(_Sidebar oldWidget) => open != oldWidget.open;
}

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
    return _Sidebar(
      open: phone ? null : showSidebar,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: showSidebar ? 1 : 0),
        duration: media.disableAnimations ? Duration.zero : sidebarDuration,
        curve: Curves.easeInOutCubic,
        child: child,
        builder: (context, value, pane) =>
            _layout(context, media, phone ? 0 : value, pane!),
      ),
    );
  }

  Widget _layout(
    BuildContext context,
    MediaQueryData media,
    double value,
    Widget pane,
  ) {
    final size = media.size;
    final hinge = isDesktop || size.width < sidebarBreakpoint
        ? null
        : fold(media);
    final overlay = isDesktop && size.width < splitBreakpoint;
    final width =
        hinge?.left ??
        (size.width * 0.34)
            .clamp(_minSidebarWidth, 328.0)
            .clamp(0.0, size.width);
    final left = overlay
        ? 0.0
        : hinge?.right ?? (width + _dividerWidth) * value;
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
