typedef BubbleState = ({bool enabled, bool expanded});

enum BubbleStatus { idle, working, unread }

typedef BubbleThread = ({
  String title,
  String emoji,
  int color,
  BubbleStatus status,
});

typedef BubbleUnread = ({
  int inbox,
  List<String> chats,
  String? reading,
  bool synced,
});

typedef PanelBounds = ({int left, int top, int width, int height});
typedef BubblePanel = ({
  String? selected,
  String? collapseTarget,
  bool dark,
  int scrim,
  PanelBounds? bounds,
});

enum BubbleFailure implements Exception { unavailable, failed }

abstract interface class BubblePlatform() {
  void listen({
    required void Function(bool) onVisibility,
    required void Function() onDisabled,
    required void Function(String?) onSelect,
    required void Function(String) onClose,
  });
  void stopListening();
  Future<BubbleState> state();
  Future<BubbleState> enable();
  Future<BubbleState> disable();
  Future<BubbleState> dismiss();
  Future<BubbleState> render({
    required BubbleUnread unread,
    required Map<String, BubbleThread> threads,
    required BubblePanel panel,
  });
}
