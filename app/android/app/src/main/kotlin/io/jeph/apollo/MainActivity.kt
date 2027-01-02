package io.jeph.apollo

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import androidx.fragment.app.FragmentActivity
import io.flutter.embedding.android.FlutterEngineConfigurator
import io.flutter.embedding.android.FlutterEngineProvider
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.TransparencyMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.systemchannels.PlatformChannel
import io.flutter.plugin.platform.PlatformPlugin
import io.jeph.apollo.assistant.AssistantPrompts
import io.jeph.apollo.assistant.InAppSheet
import io.jeph.apollo.assistant.insets
import io.jeph.apollo.overlay.ApolloApplication
import io.jeph.apollo.overlay.FILE_PICKER
import io.jeph.apollo.overlay.OverlayHost
import io.jeph.apollo.overlay.hideFocusHighlight
import io.jeph.apollo.updates.UpdateHost

private const val CHAT_FRAGMENT = "apollo.chat"

class ApolloFragment : FlutterFragment() {
    private val app get() = requireActivity().application as ApolloApplication

    override fun shouldDestroyEngineWithHost() = false

    override fun shouldRestoreAndSaveState() = false

    override fun providePlatformPlugin(activity: Activity?, flutterEngine: FlutterEngine) =
        PlatformPlugin(requireActivity(), PlatformChannel(flutterEngine.dartExecutor), this)

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        requireActivity().setContentView(view)
        view.hideFocusHighlight()
        // Android doesn't send keyboard shortcuts to a view without focus.
        view.requestFocus()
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
        parentFragmentManager.beginTransaction().remove(this).commitNowAllowingStateLoss()
    }
}

class MainActivity :
    ChatFragmentActivity(),
    FlutterEngineProvider,
    FlutterEngineConfigurator {
    private val app get() = application as ApolloApplication
    private val assistantPrompts = AssistantPrompts(this)
    private var overlay: OverlayHost? = null
    private var updates: UpdateHost? = null
    private var pendingIntent: Intent? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        app.disposeWindows()
        if (savedInstanceState == null) pendingIntent = intent
        super.onCreate(savedInstanceState)
    }

    override fun provideFlutterEngine(context: Context) = app.engine()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        app.detachChat = { fragment?.detachFromFlutterEngine() }
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        app.assistant.prompts = assistantPrompts
        val sheet = InAppSheet(app, this, flutterEngine.renderer, assistantPrompts)
        app.assistant.inAppSheet = sheet
        updates = (app as? UpdateHost.Factory)?.attachUpdates(this, messenger)
        overlay = OverlayHost(this, app.overlayPreferences, messenger) { call, reply ->
            if (call.method == FILE_PICKER) sheet.picking = call.arguments == true
            reply.success(null)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        app.detachChat = null
        app.assistant.prompts = null
        app.assistant.inAppSheet?.dispose()
        app.assistant.inAppSheet = null
        assistantPrompts.cancel()
        overlay?.dispose()
        overlay = null
        updates?.dispose()
        updates = null
    }

    override fun onStart() {
        app.disposeWindows()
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
            .shouldDelayFirstAndroidViewDraw(true)
            // Otherwise Flutter covers the other views of this activity, as Pip in flight.
            .transparencyMode(TransparencyMode.opaque)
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
        if (isFinishing) return
        overlay?.resume()
        app.shares.deliver()
    }

    override fun onPostResume() {
        super.onPostResume()
        // Dart tells each icon color only once, maybe before this activity showed its pages.
        val look = app.assistant.bubble.look ?: return
        window.insets.isAppearanceLightStatusBars =
            !look.appearance.isDark(resources.configuration)
    }

    override fun onStop() {
        app.assistant.inAppSheet?.leaveApp()
        overlay?.stop()
        super.onStop()
    }

    override fun onDestroy() {
        super.onDestroy()
        if (!isChangingConfigurations) app.releaseEngine()
    }
}

abstract class ChatFragmentActivity : FragmentActivity() {
    protected val fragment get() =
        supportFragmentManager.findFragmentByTag(CHAT_FRAGMENT) as ApolloFragment?

    override fun onPostResume() {
        super.onPostResume()
        fragment?.onPostResume()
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
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        fragment?.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }
}
