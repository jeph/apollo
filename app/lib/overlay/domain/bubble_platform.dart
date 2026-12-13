typedef BubbleAnchor = ({bool right, double fraction});
typedef BubbleState = ({bool enabled, BubbleAnchor? anchor});

typedef PanelBounds = ({int left, int top, int width, int height});
typedef BubblePanel = ({
  String? selected,
  bool dark,
  int scrim,
  PanelBounds bounds,
});

enum BubbleFailure implements Exception { unavailable, failed }

abstract interface class BubblePlatform {
  void listen({
    required void Function(BubbleAnchor?) onVisibility,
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
    required int unread,
    required Map<String, String> threads,
    required BubblePanel? panel,
  });
}
