import 'package:jni/jni.dart';
import 'package:jni_flutter/jni_flutter.dart';

bool androidDeviceLocked() => using((arena) {
  final context = JClass.forName('android/content/Context')..releasedBy(arena);
  final keyguard = JClass.forName('android/app/KeyguardManager')
    ..releasedBy(arena);
  final service =
      context
          .instanceMethodId(
            'getSystemService',
            '(Ljava/lang/String;)Ljava/lang/Object;',
          )
          .call(androidApplicationContext..releasedBy(arena), JObject.type, [
            'keyguard'.toJString()..releasedBy(arena),
          ])
        ..releasedBy(arena);
  return keyguard
      .instanceMethodId('isDeviceLocked', '()Z')
      .call(service, jboolean.type, []);
});
