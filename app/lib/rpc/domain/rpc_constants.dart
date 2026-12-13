const apolloProtocolVersion = 1;
const int rpcAttachmentChunkBytes = 1024 * 1024;

const rpcMethodHello = 'hello';
const rpcMethodVisibility = 'visibility';
const rpcMethodPair = 'pair';
const rpcMethodBeginPush = 'begin_push';
const rpcMethodConfirmPush = 'confirm_push';
const rpcMethodClearPush = 'clear_push';
const rpcMethodUploadChunk = 'upload_chunk';
const rpcMethodSend = 'send';
const rpcMethodGetAttachment = 'get_attachment';
const rpcMethodStop = 'stop';
const rpcMethodCancelQueued = 'cancel_queued';
const rpcMethodRespond = 'respond';
const rpcMethodSync = 'sync';
const rpcMethodReadInbox = 'read_inbox';
const rpcMethodReadConversation = 'read_conversation';
const rpcMethodAck = 'ack';
const rpcMethodRename = 'rename';
const rpcMethodDelete = 'delete';
const rpcMethodHistory = 'history';
const rpcMethodCommands = 'commands';

const rpcEventTurn = 'turn';
const rpcEventMessage = 'message';
const rpcEventPendingMessage = 'pending_message';
const rpcEventDelta = 'delta';
const rpcEventStep = 'step';
const rpcEventActivity = 'activity';
const rpcEventConversation = 'conversation';
const rpcEventConversationRead = 'conversation_read';
const rpcEventInbox = 'inbox';
const rpcEventPrompt = 'prompt';
const rpcEventPromptClosed = 'prompt_closed';

const relayAppPathPrefix = '/v1/app';
const relayDeviceIdQueryParam = 'device_id';
const relayChallengeIdQueryParam = 'challenge_id';
const defaultRelayConnectTimeout = Duration(seconds: 10);

const relayCloseCodePluginOffline = 4404;
const relayCloseCodePluginConnectTimeout = 4408;
const relayCloseCodeTooManyPendingSessions = 4413;

bool isHermesUnavailableRelayCloseCode(int? closeCode) {
  return closeCode == relayCloseCodePluginOffline ||
      closeCode == relayCloseCodePluginConnectTimeout ||
      closeCode == relayCloseCodeTooManyPendingSessions;
}
