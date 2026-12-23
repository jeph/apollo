import 'dart:async';

import 'package:apollo/chat/domain/message_search.dart';
import 'package:flutter/foundation.dart';

const messageSearchDelay = Duration(milliseconds: 200);

final class MessageSearchController extends ChangeNotifier {
  new({required this._search, required this._searchOlder});

  final Future<MessageSearchResult> Function(String query) _search;
  final Future<MessageSearchResult> Function(
    String query, {
    required List<MessageMatch> shown,
  })
  _searchOlder;
  Timer? _delay;
  String _query = '';
  int _request = 0;
  MessageSearchResult? _result;
  bool _isSearching = false;
  bool _isLoadingMore = false;

  MessageSearchResult? get result => _result;

  bool get isSearching => _isSearching;

  void updateQuery(String text) {
    final query = text.trim();
    if (query == _query) return;
    _query = query;
    _request++;
    _isLoadingMore = false;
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

  void retryLoadingMore() {
    final shown = _result;
    if (shown == null) return;
    _result = (matches: shown.matches, reach: MessageSearchReach.hasMore);
    notifyListeners();
  }

  Future<void> loadMore() async {
    final shown = _result;
    if (_isLoadingMore ||
        _isSearching ||
        shown?.reach != MessageSearchReach.hasMore) {
      return;
    }
    _isLoadingMore = true;
    final request = _request;
    final result = await _searchOlder(_query, shown: shown!.matches);
    if (request != _request) return;
    _isLoadingMore = false;
    _result = result;
    notifyListeners();
  }

  Future<void> _run() async {
    _delay?.cancel();
    final request = ++_request;
    _isLoadingMore = false;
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
