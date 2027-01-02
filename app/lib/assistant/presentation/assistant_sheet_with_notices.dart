import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_sheet.dart';
import 'package:apollo/assistant/presentation/living_bubble.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/notifications/presentation/notice_host.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:flutter/widgets.dart';

/// The sheet where Flutter itself slides it out. It starts to leave once [chat]
/// is null.
class const AssistantSheetWithNotices({
  required final AssistantController controller,
  required final ChatController? chat,
  required final VoidCallback onOpenApp,
  required final VoidCallback onLeft,
  final ValueChanged<Rect>? onMoved,

  /// Null where the platform draws the bubble.
  final BubblePictures? bubble,
  final bool fillsScreen = true,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      if (chat case final chat?)
        NoticeHost(
          key: ObjectKey(chat),
          controller: chat,
          showingChat: !isDesktop || controller.place == AssistantPlace.chat,
          showBanners: false,
          child: const SizedBox.shrink(),
        ),
      AssistantSheet(
        key: ValueKey(controller.openings),
        controller: controller,
        onOpenApp: onOpenApp,
        onMoved: onMoved,
        isLeaving: chat == null,
        onLeft: onLeft,
        bubble: bubble,
        fillsScreen: fillsScreen,
      ),
    ],
  );
}
