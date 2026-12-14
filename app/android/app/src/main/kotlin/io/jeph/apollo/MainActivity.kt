package io.jeph.apollo

import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import androidx.fragment.app.FragmentActivity
import io.flutter.embedding.android.FlutterEngineConfigurator
import io.flutter.embedding.android.FlutterEngineProvider
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.android.TransparencyMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.OverlayHost
import io.jeph.apollo.overlay.ScreenshotRequest
import io.jeph.apollo.updates.UpdateHost

class MainActivity : ApolloActivity(RenderMode.surface, TransparencyMode.opaque)

class BubbleActivity : ApolloActivity(RenderMode.texture, TransparencyMode.transparent) {
    internal val screenshot = ScreenshotRequest(this)

    override fun dispatchTouchEvent(event: MotionEvent): Boolean =
        screenshot.pending || super.dispatchTouchEvent(event)

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) screenshot.onFocus()
    }

    override fun onPostResume() {
        super.onPostResume()
        if (hasWindowFocus()) screenshot.onFocus()
    }

    override fun onPause() {
        screenshot.onPause()
        super.onPause()
    }
}

private const val CHAT_FRAGMENT = "apollo.chat"

class ApolloFragment : FlutterFragment() {
    private val app get() = requireActivity().application as ApolloApplication

    override fun shouldDestroyEngineWithHost() = false

    override fun shouldRestoreAndSaveState() = false

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        requireActivity().setContentView(view)
        setFrameworkHandlesBack(app.frameworkHandlesBack)
    }

    override fun setFrameworkHandlesBack(frameworkHandlesBack: Boolean) {
        super.setFrameworkHandlesBack(frameworkHandlesBack)
        app.frameworkHandlesBack = frameworkHandlesBack
    }

    override fun onDestroyView() {
        val panel = requireView()
        // Flutter must remove its window focus listener before the view leaves the window.
        super.onDestroyView()
        (panel.parent as ViewGroup).removeView(panel)
    }

    override fun detachFromFlutterEngine() {
        // Handoffs normally happen after the outgoing activity saved its state.
        val host = requireActivity()
        parentFragmentManager.beginTransaction().remove(this).commitNowAllowingStateLoss()
        if (host is BubbleActivity) host.finishAndRemoveTask()
    }
}

abstract class ApolloActivity(
    private val renderMode: RenderMode,
    private val transparency: TransparencyMode,
) : FragmentActivity(), FlutterEngineProvider, FlutterEngineConfigurator {
    private val app get() = application as ApolloApplication
    private val fragment get() =
        supportFragmentManager.findFragmentByTag(CHAT_FRAGMENT) as ApolloFragment?
    private var overlay: OverlayHost? = null
    private var updates: UpdateHost? = null
    private var pendingIntent: Intent? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        app.chatHosts++
        if (savedInstanceState == null) pendingIntent = intent
        super.onCreate(savedInstanceState)
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine =
        app.chatEngine ?: FlutterEngine(app).also { app.chatEngine = it }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        if (BuildConfig.FLAVOR == "prod") {
            updates = UpdateHost(this, app.updater, MethodChannel(messenger, "apollo/updates"))
        }
        overlay = OverlayHost(
            this,
            app.overlayPreferences,
            MethodChannel(messenger, "apollo/bubbles"),
        )
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        overlay?.dispose()
        overlay = null
        updates?.dispose()
        updates = null
    }

    override fun onStart() {
        super.onStart()
        val warm = app.chatEngine != null
        if (fragment == null) attachChat()
        requireNotNull(overlay).start()
        if (isFinishing) return
        val launch = pendingIntent ?: return
        pendingIntent = null
        if (warm) fragment?.onNewIntent(launch)
        updates?.launch(launch)
    }

    private fun attachChat() {
        val chat = FlutterFragment.NewEngineFragmentBuilder(ApolloFragment::class.java)
            .renderMode(renderMode)
            .transparencyMode(transparency)
            .shouldDelayFirstAndroidViewDraw(renderMode == RenderMode.surface)
            .shouldAutomaticallyHandleOnBackPressed(true)
            .build<ApolloFragment>()
        supportFragmentManager.beginTransaction().add(chat, CHAT_FRAGMENT).commitNow()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (overlay == null) {
            pendingIntent = intent
            return
        }
        fragment?.onNewIntent(intent)
        updates?.launch(intent)
    }

    override fun onResume() {
        super.onResume()
        if (!isFinishing) overlay?.resume()
    }

    override fun onPostResume() {
        super.onPostResume()
        fragment?.onPostResume()
    }

    override fun onStop() {
        overlay?.stop()
        super.onStop()
    }

    override fun onDestroy() {
        super.onDestroy()
        app.chatHosts--
        if (app.chatHosts == 0 && !isChangingConfigurations) {
            app.chatEngine?.destroy()
            app.chatEngine = null
            app.frameworkHandlesBack = false
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        fragment?.onUserLeaveHint()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        fragment?.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        fragment?.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }
}
