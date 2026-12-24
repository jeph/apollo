import 'dart:convert';
import 'dart:typed_data';

import 'package:apollo/shared/base64url.dart';
import 'package:apollo/shared/crypto/sha256_digest.dart';

typedef NoticeApproval = ({
  String promptId,
  String approveLabel,
  String denyLabel,
});

typedef NoticeIdentity = ({String tag, int id});

Future<NoticeIdentity> noticeIdentity(
  Sha256Digest sha256,
  String destination,
) async {
  final digest = await sha256.hash(utf8.encode(destination));
  final id = ByteData.sublistView(digest).getUint32(0) & 0x7fffffff;
  return (tag: encodeBase64UrlNoPad(digest), id: id == 0 ? 1 : id);
}

final class SystemNotice {
  const new({
    required this.destination,
    required this.tag,
    required this.id,
    required this.title,
    required this.body,
    required this.waiting,
    this.messageId,
    this.approval,
  });

  final String destination;
  final String tag;
  final int id;
  final String title;
  final String body;
  final bool waiting;
  final int? messageId;
  final NoticeApproval? approval;
}
