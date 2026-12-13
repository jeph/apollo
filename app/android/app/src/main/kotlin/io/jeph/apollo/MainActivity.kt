package io.jeph.apollo

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterActivityLaunchConfigs.BackgroundMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.OverlayHost
import io.jeph.apollo.updates.UpdateHost

class MainActivity : FlutterActivity() {
    private lateinit var overlay: OverlayHost
    private var updates: UpdateHost? = null

    override fun getBackgroundMode() = BackgroundMode.transparent

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        if (BuildConfig.FLAVOR == "prod") {
            updates = UpdateHost(
                this,
                (application as ApolloApplication).updater,
                MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "apollo/updates"),
            )
        }
        overlay = OverlayHost(
            this,
            (application as ApolloApplication).overlayPreferences,
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "apollo/bubbles"),
        )
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) {
            overlay.launch(intent)
            updates?.launch(intent)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        overlay.launch(intent)
        updates?.launch(intent)
    }

    override fun onStart() {
        super.onStart()
        overlay.start()
    }

    override fun onResume() {
        super.onResume()
        overlay.resume()
    }

    override fun onStop() {
        overlay.stop()
        super.onStop()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        overlay.dispose()
        updates?.dispose()
        updates = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
