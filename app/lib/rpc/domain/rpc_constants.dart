const apolloProtocolVersion = 1;

const rpcMethodHello = 'hello';
const rpcMethodPair = 'pair';
const rpcMethodSend = 'send';
const rpcMethodStop = 'stop';

const rpcEventTurn = 'turn';
const rpcEventMessage = 'message';
const rpcEventDelta = 'delta';

const relayAppPathPrefix = '/v1/app';
const relayDeviceIdQueryParam = 'device_id';

const relayCloseCodePluginOffline = 4404;
const relayCloseCodePluginConnectTimeout = 4408;
const relayCloseCodeTooManyPendingSessions = 4413;
