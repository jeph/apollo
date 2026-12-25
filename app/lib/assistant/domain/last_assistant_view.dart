import 'package:apollo/assistant/domain/assistant_place.dart';

/// What the assistant's card shows. A chat without an id is a new one.
typedef AssistantView = ({AssistantPlace place, String? conversationId});

const AssistantView newChatView = (
  place: AssistantPlace.chat,
  conversationId: null,
);

abstract interface class AssistantViewRepository() {
  /// Null until something is saved.
  Future<AssistantView?> load();

  Future<void> save(AssistantView view);
}

/// What the assistant showed when it was last open, also after a restart.
final class LastAssistantView._(
  final AssistantViewRepository _repository,
  var AssistantView? _value,
) {
  static Future<LastAssistantView> load(
    AssistantViewRepository repository,
  ) async => LastAssistantView._(repository, await repository.load());

  /// Null before the first opening.
  AssistantView? get value => _value;

  void remember(AssistantView view) {
    if (_value == view) return;
    _value = view;
    _repository.save(view).ignore();
  }
}
