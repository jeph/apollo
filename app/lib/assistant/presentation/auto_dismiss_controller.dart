import 'package:apollo/assistant/domain/auto_dismiss.dart';
import 'package:flutter/foundation.dart';

/// Loaded once, because the assistant must not wait for it when it opens.
final class AutoDismissController._(
  final AutoDismissRepository _repository,
  var Duration? _after,
) extends ChangeNotifier {
  static Future<AutoDismissController> load(
    AutoDismissRepository repository,
  ) async => AutoDismissController._(repository, await repository.load());

  /// Null while chats stay until the user takes them out.
  Duration? get after => _after;

  Future<void> choose(Duration? after) async {
    await _repository.save(after);
    _after = after;
    notifyListeners();
  }
}
