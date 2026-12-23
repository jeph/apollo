import 'dart:async';

import 'package:apollo/chat/domain/message_search.dart';
import 'package:flutter/foundation.dart';

const messageSearchDelay = Duration(milliseconds: 200);

final class MessageSearchController extends ChangeNotifier {
  new(this._search);

  final Future<MessageSearchResult> Function(String query) _search;
  Timer? _delay;
  String _query = '';
  int _request = 0;
  MessageSearchResult? _result;
  bool _isSearching = false;

  MessageSearchResult? get result => _result;

  bool get isSearching => _isSearching;

  void updateQuery(String text) {
    final query = text.trim();
    if (query == _query) return;
    _query = query;
    _request++;
    _delay?.cancel();
    _isSearching = query.isNotEmpty;
    if (_isSearching) {
      _delay = Timer(messageSearchDelay, () => unawaited(_run()));
    } else {
      _result = null;
    }
    notifyListeners();
  }

  void refresh() {
    if (_query.isNotEmpty) unawaited(_run());
  }

  Future<void> _run() async {
    _delay?.cancel();
    final request = ++_request;
    final result = await _search(_query);
    if (request != _request) return;
    _result = result;
    _isSearching = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _request++;
    _delay?.cancel();
    super.dispose();
  }
}
