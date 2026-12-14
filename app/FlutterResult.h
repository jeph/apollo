#import <TargetConditionals.h>
#if TARGET_OS_OSX
#import <FlutterMacOS/FlutterMacOS.h>
#else
#import <Flutter/Flutter.h>
#endif

// Flutter exports its singleton as a mutable pointer. Keep the sentinel inside the platform channel.
NS_SWIFT_UI_ACTOR static inline void ApolloMethodNotImplemented(FlutterResult _Nonnull result) {
  result(FlutterMethodNotImplemented);
}
