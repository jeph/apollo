import 'dart:convert';
import 'dart:typed_data';

import 'package:apollo/shared/crypto/sha256_digest.dart';

typedef NoticeApproval = ({
  String promptId,
  String approveLabel,
  String denyLabel,
});

Future<int> noticeId(Sha256Digest sha256, String destination) async {
  final digest = await sha256.hash(utf8.encode(destination));
  return ByteData.sublistView(digest).getUint32(0) & 0x7fffffff;
}

final class SystemNotice {
  const new({
    required this.destination,
    required this.id,
    required this.title,
    required this.body,
    required this.waiting,
    this.messageId,
    this.approval,
  });

  final String destination;
  final int id;
  final String title;
  final String body;
  final bool waiting;
  final int? messageId;
  final NoticeApproval? approval;
}
