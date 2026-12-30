const apolloProtocolVersion = 1;
const int rpcAttachmentChunkBytes = 256 * 1024;
const maxInFlightAttachmentChunks = 4;
const maxAndroidTargetLength = 200;
const maxAndroidDetailLength = 500;

const relayAppPathPrefix = '/v1/app';
const relayDeviceIdQueryParam = 'device_id';
const relayChallengeIdQueryParam = 'challenge_id';
const relayPasswordHeader = 'Apollo-Relay-Password';
const defaultRelayConnectTimeout = Duration(seconds: 10);
const waitingConnectionCheckInterval = Duration(seconds: 10);
const quietConnectionCheckInterval = Duration(seconds: 30);
const networkChangeCheckInterval = Duration(seconds: 3);

const gatewayLogTag = 'gateway';
const relayCloseCodeAppRefused = 4403;
const relayCloseCodePluginOffline = 4404;
const relayCloseCodePluginConnectTimeout = 4408;
const relayCloseCodeTooManyPendingSessions = 4413;

bool isHermesUnavailableRelayCloseCode(int? closeCode) {
  return closeCode == relayCloseCodePluginOffline ||
      closeCode == relayCloseCodePluginConnectTimeout ||
      closeCode == relayCloseCodeTooManyPendingSessions;
}
