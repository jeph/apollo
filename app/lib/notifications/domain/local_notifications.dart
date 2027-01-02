import 'dart:async';
import 'dart:convert';

import 'package:apollo/chat/domain/approval_wording.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/chat_service.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/notifications/domain/notice.dart';
import 'package:apollo/notifications/domain/notification_service.dart';
import 'package:apollo/notifications/domain/push_binding.dart';
import 'package:apollo/notifications/domain/push_messaging.dart';
import 'package:apollo/notifications/domain/system_notice.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/shared/crypto/sha256_digest.dart';
import 'package:pool/pool.dart';

typedef PostedNotice = ({
  int id,
  String destination,
  int? messageId,
  String? promptId,
});

abstract interface class LocalNotificationCenter() {
  Future<String?> consent();
  Future<void> saveConsent(String? pairing);
  Future<bool> requestPermission();
  Future<bool> isEnabled();
  Future<void> openSettings();
  Stream<PushTap> get opened;
  Future<PushTap?> initialDestination();
  Future<List<PostedNotice>> posted(String pairing);
  Future<void> show(
    String pairing,
    PostedNotice notice,
    String title,
    String body,
  );
  Future<void> cancel(int id);
  Future<void> clear();
}

final class LocalNotifications({
  required final LocalNotificationCenter _center,
  required final ChatService _chat,
  required final Sha256Digest _sha256,
  required final bool Function() _sheetFocused,
  required final Future<void> Function() _openWindow,
}) implements NotificationService {
  final _writes = Pool(1);
  final _subscriptions = <StreamSubscription<void>>[];
  final _pending = <Notice, Timer>{};
  final _posted = <int, PostedNotice>{};
  final _duePrompts = <String>{};
  String? _pairing;
  PairedGateway? _approved;
  PairedGateway? _attached;
  bool _foreground = true;
  int _generation = 0;
  int _tap = 0;

  bool get allowed => _approved != null;
  bool get _inFront => _foreground || _sheetFocused();

  Future<String> _key(PairedGateway gateway) =>
      PushBinding(_sha256).pairing(gateway.mailboxId, gateway.deviceId);

  Future<void> restore(PairedGateway? gateway) async {
    final saved = await _center.consent();
    if (saved != null && gateway != null && saved == await _key(gateway)) {
      _approved = gateway;
      _pairing = saved;
    } else {
      if (saved != null) await _center.saveConsent(null);
      await _center.clear();
    }
  }

  @override
  Future<bool> allow(PairedGateway gateway) async {
    final generation = ++_generation;
    try {
      if (!await _center.requestPermission()) return false;
      final key = await _key(gateway);
      return await _writes.withResource(() async {
        if (_generation != generation) return false;
        await _center.saveConsent(key);
        if (_generation != generation) {
          await _center.saveConsent(null);
          return false;
        }
        _approved = gateway;
        _pairing = key;
        return true;
      });
    } on MessagingUnavailable {
      return false;
    }
  }

  Future<bool> isEnabled() => _center.isEnabled();

  Future<void> openSettings() => _center.openSettings();

  @override
  void attach(PairedGateway gateway, void Function(String) navigate) {
    if (_attached == gateway || _approved != gateway) return;
    _attached = gateway;
    final generation = _generation;
    _subscriptions.addAll([
      _chat.watchNotices().listen(_receive),
      _chat.seenNotices.listen(
        (id) => _discard((notice) => notice.eventId == id),
      ),
      _chat.readPositions.listen(_read),
      _chat.watchOpenPrompts().listen((open) => _promptsChanged(prompts: open)),
      _chat.conversationSyncChanges.listen((_) => _promptsChanged()),
      _chat.watchDeletedConversations().listen(_deleted),
      _center.opened.listen((tap) {
        if (tap.pairing == _pairing) {
          unawaited(_open(Future.syncValue(tap), ++_tap, navigate));
        }
      }),
    ]);
    unawaited(_open(_center.initialDestination(), _tap, navigate));
    _write(() async {
      final posted = await _center.posted(_pairing!);
      if (_generation != generation) return;
      for (final notice in posted) {
        _posted[notice.id] = notice;
      }
      if (_posted.isEmpty) return;
      final reads = await cachedNotificationReads(_chat);
      if (_generation != generation) return;
      _read(reads);
      _promptsChanged();
    });
  }

  Future<void> _open(
    Future<PushTap?> tapped,
    int sequence,
    void Function(String) navigate,
  ) async {
    try {
      final tap = await tapped;
      if (tap == null ||
          tap.pairing != _pairing ||
          !await _center.isEnabled() ||
          sequence != _tap) {
        return;
      }
      await _openWindow();
      if (sequence == _tap) navigate(tap.destination);
    } on MessagingUnavailable {
      return;
    }
  }

  @override
  void setForeground({required bool active}) => _foreground = active;

  void _receive(Notice notice) {
    if (_inFront) return;
    final chat = notice.conversationId;
    final oldest = notice.promptId == null
        ? null
        : _chat
              .openPromptsFor(chat)
              .where((prompt) => prompt.kind.isHermesWaiting)
              .firstOrNull
              ?.promptId;
    final remind =
        oldest != null &&
        !_pending.keys.any((other) => other.promptId == oldest);
    _pending[notice] = Timer(const Duration(seconds: 3), () {
      if (_inFront) {
        _pending.remove(notice);
        return;
      }
      if (notice.promptId case final prompt?) {
        _pending.remove(notice);
        _duePrompts.add(prompt);
        if (remind) _duePrompts.add(oldest);
        _promptsChanged(remind: remind ? chat : null);
        return;
      }
      _write(() async {
        try {
          await _deliver(notice);
        } finally {
          _pending.remove(notice);
        }
      });
    });
  }

  Future<void> _deliver(Notice notice) async {
    final chat = notice.conversationId;
    final message = notice.messageId ?? notice.cardId;
    final id = await noticeId(_sha256, message == null ? 'notice:$chat' : chat);
    var title = notice.inboxTitle ?? 'Inbox';
    if (notice.kind != NoticeKind.inbox) {
      final thread = await _chat.watchConversation(chat).first;
      if (notice.isReadThrough(thread?.lastReadMessageId)) return;
      title = _title(thread?.title);
    } else if ((await _chat.inboxReadThrough() ?? 0) >= message!) {
      return;
    }
    if (message != null && (_posted[id]?.messageId ?? 0) >= message) return;
    final posted = (
      id: id,
      destination: chat,
      messageId: message,
      promptId: null,
    );
    if (!_pending.containsKey(notice) || _inFront) return;
    await _post(posted, title, notice.preview ?? notice.body);
  }

  void _read(Map<String, int> positions) {
    _discard(
      (notice) =>
          notice.isReadThrough(positions[notice.conversationId]) ||
          (notice.cardId != null &&
              (positions[notice.conversationId] ?? 0) >= notice.cardId!),
    );
    _withdraw(
      (notice) =>
          notice.messageId != null &&
          (positions[notice.destination] ?? 0) >= notice.messageId!,
    );
  }

  void _deleted(String chat) {
    _discard((notice) => notice.conversationId == chat);
    _withdraw((notice) => notice.destination == chat);
  }

  void _discard(bool Function(Notice) matches) {
    _pending.removeWhere((notice, timer) {
      if (!matches(notice)) return false;
      timer.cancel();
      return true;
    });
  }

  void _withdraw(bool Function(PostedNotice) matches) {
    _write(() async {
      for (final notice in _posted.values.where(matches).toList()) {
        await _center.cancel(notice.id);
        _posted.remove(notice.id);
      }
    });
  }

  void _promptsChanged({
    String? remind,
    Map<String, List<ChatActivePrompt>>? prompts,
  }) {
    if (!_chat.conversationsSynced) return;
    prompts ??= _chat.openPrompts;
    final open = {
      for (final group in prompts.values)
        for (final prompt in group) prompt.promptId,
    };
    _duePrompts.retainAll(open);
    _discard(
      (notice) => notice.promptId != null && !open.contains(notice.promptId),
    );
    _withdraw(
      (notice) => notice.promptId != null && !open.contains(notice.promptId),
    );
    for (final MapEntry(key: chat, value: group) in prompts.entries) {
      final first = group
          .where((prompt) => prompt.kind.isHermesWaiting)
          .firstOrNull;
      if (first == null || !_duePrompts.contains(first.promptId)) continue;
      _write(() async {
        final id = await noticeId(_sha256, 'notice:$chat');
        if (chat != remind && _posted[id]?.promptId == first.promptId) return;
        final thread = await _chat.watchConversation(chat).first;
        if (!_chat.conversationsSynced ||
            !_duePrompts.contains(first.promptId)) {
          return;
        }
        if (_inFront) {
          _duePrompts.remove(first.promptId);
          return;
        }
        final title = _title(thread?.title);
        final notice = (
          id: id,
          destination: chat,
          promptId: first.promptId,
          messageId: null,
        );
        switch (first.content) {
          case ChatQuestionPrompt(:final question):
            await _post(notice, title, question);
          case final ChatApprovalPrompt approval:
            final reason = approvalReason(approval);
            final body = [
              approval.command,
              if (reason != null) '$approvalReasonLabel: $reason',
            ].join('\n');
            await _post(notice, 'Approval needed · $title', body);
          default:
            return;
        }
      });
    }
  }

  String _title(String? title) =>
      title == null || title.isEmpty ? 'Hermes' : title;

  Future<void> _post(PostedNotice notice, String title, String body) async {
    final generation = _generation;
    final text = LineSplitter.split(body.trim())
        .take(3)
        .map((line) {
          if (line.length <= maxConversationPreviewCharacters) return line;
          return deriveMessagePreview(line);
        })
        .join('\n');
    await _center.show(_pairing!, notice, deriveMessagePreview(title), text);
    if (generation == _generation) _posted[notice.id] = notice;
  }

  void _write(Future<void> Function() action) {
    final generation = _generation;
    unawaited(
      _writes.withResource(() async {
        if (generation != _generation) return;
        try {
          await action();
        } on MessagingUnavailable {
          return;
        }
      }),
    );
  }

  @override
  void detach() {
    _generation++;
    _tap++;
    _attached = null;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    _discard((_) => true);
    _posted.clear();
    _duePrompts.clear();
  }

  @override
  Future<void> forget(PairedGateway gateway) async {
    if (_approved != null && _approved != gateway) return;
    detach();
    _approved = null;
    _pairing = null;
    try {
      await _writes.withResource(() async {
        await _center.saveConsent(null);
        await _center.clear();
      });
    } on MessagingUnavailable {
      return;
    }
  }

  @override
  void dispose() => detach();
}
