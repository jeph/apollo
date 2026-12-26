import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/pairing/domain/pairing_ports.dart';
import 'package:apollo/shared/named_exception.dart';

sealed class const ChatException(super.message) extends NamedException;

final class const ChatGatewayUnavailableException(
  super.message, {
  final ChatUnreachableReason reason = ChatUnreachableReason.hermes,
}) extends ChatException;

final class const ChatVersionMismatchException(
  super.message, {
  required final ProtocolMismatch mismatch,
}) extends ChatGatewayUnavailableException;

final class const ChatAttachmentUnavailableException(super.message)
    extends ChatException;

final class const ChatSendRejectedException(super.message)
    extends ChatException;

final class const ChatConversationNotFoundException(super.message)
    extends ChatException;

final class const ChatConversationConflictException(super.message)
    extends ChatException;

final class const ChatUnauthorizedException(super.message)
    extends ChatException;
