import 'dart:ui' as ui;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:material_ui/material_ui.dart';

enum ChatNavigation {
  phone,
  collapsed,
  split;

  static ChatNavigation of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Navigation>()?.mode ?? phone;
}

class _Navigation extends InheritedWidget {
  const new({required this.mode, required super.child});

  final ChatNavigation mode;

  @override
  bool updateShouldNotify(_Navigation oldWidget) => mode != oldWidget.mode;
}

class ChatWorkspace extends StatelessWidget {
  const new({
    required this.sidebar,
    required this.showSidebar,
    required this.child,
    super.key,
  });

  final Widget sidebar;
  final bool showSidebar;
  final Widget child;

  static const sidebarDuration = Duration(milliseconds: 240);
  static const sidebarBreakpoint = 600.0;
  static const splitBreakpoint = 800.0;
  static const _columnWidth = 720.0;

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
    final phone = media.size.width < sidebarBreakpoint;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: showSidebar ? 1 : 0),
      duration: sidebarDuration,
      curve: Curves.easeInOutCubic,
      child: child,
      builder: (context, value, pane) => _layout(
        context,
        media,
        phone ? 0 : value,
        _Navigation(
          mode: phone
              ? ChatNavigation.phone
              : value > 0
              ? ChatNavigation.split
              : ChatNavigation.collapsed,
          child: pane!,
        ),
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
    final hinge = size.width < sidebarBreakpoint ? null : fold(media);
    final width = hinge?.left ?? (size.width * 0.34).clamp(288.0, 360.0);
    final left = hinge?.right ?? (width + 1) * value;
    final contentWidth = (size.width - left).clamp(0.0, _columnWidth);
    final start = left + (size.width - left - contentWidth) / 2;
    final content = Rect.fromLTRB(
      start,
      0,
      size.width - (start - left),
      size.height,
    );
    final colors = context.apolloColors;
    return ColoredBox(
      color: colors.bg,
      child: Row(
        textDirection: TextDirection.ltr,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (value > 0)
            ClipRect(
              child: Align(
                alignment: Alignment.centerRight,
                widthFactor: value,
                child: SizedBox(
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
              ),
            ),
          if (hinge != null) SizedBox(width: width * (1 - value)),
          ColoredBox(
            color: colors.line,
            child: SizedBox(width: hinge?.width ?? value),
          ),
          Expanded(
            key: const ValueKey('chat-pane'),
            child: Center(
              child: SizedBox(
                width: contentWidth,
                height: size.height,
                child: MediaQuery(
                  data: media
                      .removeDisplayFeatures(content)
                      .copyWith(size: content.size),
                  child: pane,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
