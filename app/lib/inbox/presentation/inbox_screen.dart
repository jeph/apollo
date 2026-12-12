import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:apollo/chat/presentation/chat_top_bar.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/inbox/presentation/inbox_card_view.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

class InboxScreen extends StatefulWidget {
  const new({
    required this.cards,
    required this.now,
    required this.onOpenMenu,
    required this.onStartNewConversation,
    required this.onOpenCard,
    required this.onRead,
    super.key,
  });

  final List<InboxCard> cards;
  final DateTime now;
  final VoidCallback onOpenMenu;
  final VoidCallback onStartNewConversation;
  final ValueChanged<InboxCard> onOpenCard;
  final ValueChanged<int> onRead;

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> with WidgetsBindingObserver {
  final GlobalKey _listKey = GlobalKey();
  int? _lastSeen;
  int? _firstUnread;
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

  void _updateUnread([int start = 0]) {
    final seen = _lastSeen;
    final index = widget.cards.indexWhere(
      (card) => !card.isRead && (seen == null || card.cardId > seen),
      start,
    );
    _firstUnread = index == -1 ? null : widget.cards[index].cardId;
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
    if (_readScheduled || _firstUnread == null) {
      return;
    }
    _readScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _readScheduled = false;
      _readVisibleCards();
    });
  }

  void _readVisibleCards() {
    final unread = _firstUnread;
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
    for (
      var child = list.firstChild;
      child != null;
      child = list.childAfter(child)
    ) {
      final row = list.indexOf(child);
      if (row.isOdd) {
        continue;
      }
      final index = _cardIndex(row);
      final card = widget.cards[index];
      if (card.cardId < unread) {
        return;
      }
      final start = list.childMainAxisPosition(child);
      if (start >= list.geometry!.paintExtent) {
        return;
      }
      if (start + child.size.height <= 0) {
        continue;
      }
      _lastSeen = card.cardId;
      _updateUnread(index + 1);
      widget.onRead(card.cardId);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ModalRoute.isCurrentOf(context) != false) {
      _scheduleRead();
    }
    return Scaffold(
      body: Column(
        children: [
          ChatTopBar(
            title: 'Inbox',
            onOpenMenu: widget.onOpenMenu,
            trailing: ApolloRoundIconButton(
              tooltip: 'New conversation',
              onPressed: widget.onStartNewConversation,
              icon: const Icon(Icons.add_comment_outlined),
            ),
          ),
          Expanded(
            child: SafeArea(
              top: false,
              child: widget.cards.isEmpty
                  ? Center(
                      child: Text(
                        'No messages from Hermes yet',
                        style: ApolloTypography.rowValue(context.apolloColors),
                      ),
                    )
                  : _buildList(),
            ),
          ),
        ],
      ),
    );
  }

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

  Widget _buildList() {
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
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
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
