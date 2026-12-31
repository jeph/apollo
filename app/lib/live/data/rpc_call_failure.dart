import 'package:apollo/live/domain/call_end.dart';
import 'package:apollo/rpc/domain/rpc_exceptions.dart';

CallFailure callFailureOf(ApolloRpcException error) => switch (error) {
  LiveNotSignedInRpcException() => const NotSignedIn(),
  LiveUsedUpRpcException(:final resetsAt) => UsedUp(resetsAt: resetsAt),
  LiveRefusedRpcException(:final providerMessage) => CallRefused(
    providerMessage: providerMessage,
  ),
  _ => const CallUnavailable(),
};
