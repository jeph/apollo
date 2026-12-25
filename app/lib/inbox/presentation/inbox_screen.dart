import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:apollo/chat/presentation/chat_top_bar.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/inbox/presentation/inbox_card_view.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

class InboxScreen extends StatefulWidget {
  const new({
    required this.cards,
    required this.now,
    required VoidCallback this.onOpenMenu,
    required this.onStartNewConversation,
    required this.onOpenCard,
    required this.onRead,
    super.key,
  });

  /// Only the messages, as tall as they are.
  const new list({
    required this.cards,
    required this.now,
    required this.onOpenCard,
    required this.onRead,
    super.key,
  }) : onOpenMenu = null,
       onStartNewConversation = null;

  final List<InboxCard> cards;
  final DateTime now;
  final VoidCallback? onOpenMenu;
  final VoidCallback? onStartNewConversation;
  final ValueChanged<InboxCard> onOpenCard;
  final ValueChanged<int> onRead;

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState()
    extends State<InboxScreen>
    with WidgetsBindingObserver {
  final GlobalKey _listKey = GlobalKey();
  int _lastSeen = 0;
  int? _lowestUnreadId;
  bool _readScheduled = false;

  @override
  void initState() {
    super.initState();
    _updateUnread();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(covariant InboxScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cards != widget.cards) {
      _updateUnread();
    }
  }

  void _updateUnread() {
    int? lowest;
    for (final card in widget.cards) {
      if (card.isRead || card.cardId <= _lastSeen) continue;
      if (lowest == null || card.cardId < lowest) lowest = card.cardId;
    }
    _lowestUnreadId = lowest;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _scheduleRead();
      WidgetsBinding.instance.ensureVisualUpdate();
    }
  }

  void _scheduleRead() {
    if (_readScheduled || _lowestUnreadId == null) {
      return;
    }
    _readScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _readScheduled = false;
      _readVisibleCards();
    });
  }

  void _readVisibleCards() {
    final unread = _lowestUnreadId;
    if (!mounted ||
        unread == null ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        ModalRoute.isCurrentOf(context) == false ||
        (context.findAncestorWidgetOfExactType<Offstage>()?.offstage ??
            false)) {
      return;
    }
    final list = _listKey.currentContext?.findRenderObject();
    if (list is! RenderSliverList || list.geometry?.visible != true) {
      return;
    }
    var throughId = _lastSeen;
    for (
      var child = list.firstChild;
      child != null;
      child = list.childAfter(child)
    ) {
      final row = list.indexOf(child);
      if (row.isOdd) {
        continue;
      }
      final start = list.childMainAxisPosition(child);
      if (start >= list.geometry!.paintExtent) break;
      if (start + child.size.height <= 0) continue;
      final id = widget.cards[_cardIndex(row)].cardId;
      if (id > throughId) throughId = id;
    }
    if (throughId < unread) return;
    _lastSeen = throughId;
    _updateUnread();
    widget.onRead(throughId);
  }

  @override
  Widget build(BuildContext context) {
    if (ModalRoute.isCurrentOf(context) != false) {
      _scheduleRead();
    }
    final openMenu = widget.onOpenMenu;
    if (openMenu == null) {
      return widget.cards.isEmpty
          ? Padding(
              padding: const EdgeInsets.fromLTRB(24, 32, 24, 56),
              child: _buildEmpty(),
            )
          : _buildList(20, fitsContent: true);
    }
    return Scaffold(
      body: ChatPane(
        header: ChatTopBar(
          title: 'Inbox',
          onOpenMenu: openMenu,
          onStartNewConversation: widget.onStartNewConversation,
        ),
        child: SafeArea(
          top: false,
          child: widget.cards.isEmpty
              ? Center(child: _buildEmpty())
              : LayoutBuilder(
                  builder: (_, constraints) => _buildList(
                    ChatColumn.gutter(constraints.maxWidth) + 20,
                    fitsContent: false,
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildEmpty() => Text(
    'No messages from Hermes yet',
    textAlign: TextAlign.center,
    style: ApolloTypography.rowValue(context.apolloColors),
  );

  int _cardIndex(int row) => widget.cards.length - 1 - row ~/ 2;

  Widget _buildRow(BuildContext context, int row) {
    final index = _cardIndex(row);
    final card = widget.cards[index];
    if (row.isEven) {
      return InboxCardView(
        key: ValueKey<String>('inbox-card-${card.cardId}'),
        card: card,
        onOpen: () => widget.onOpenCard(card),
      );
    }
    final showDate =
        index == 0 ||
        !isSameLocalDay(widget.cards[index - 1].createdAt, card.createdAt);
    return Padding(
      padding: EdgeInsets.only(top: index == 0 ? 0 : 16),
      child: showDate
          ? InboxDayHeader(createdAt: card.createdAt, now: widget.now)
          : null,
    );
  }

  Widget _buildList(double inset, {required bool fitsContent}) {
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.depth == 0) {
          _scheduleRead();
        }
        return false;
      },
      child: CustomScrollView(
        key: const ValueKey<String>('inbox-list'),
        reverse: true,
        shrinkWrap: fitsContent,
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(inset, 10, inset, isDesktop ? 32 : 16),
            sliver: SliverList.builder(
              key: _listKey,
              itemCount: widget.cards.length * 2,
              itemBuilder: _buildRow,
            ),
          ),
        ],
      ),
    );
  }
}
