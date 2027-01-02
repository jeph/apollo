package io.jeph.apollo.overlay

import android.app.Application
import android.content.Context
import android.content.SharedPreferences
import android.content.res.Configuration
import android.graphics.PointF
import androidx.core.content.edit
import com.cloudwebrtc.webrtc.audio.AudioSwitchManager
import io.flutter.embedding.engine.FlutterEngine
import io.jeph.apollo.agent.agentName
import io.jeph.apollo.assistant.AssistantHost
import io.jeph.apollo.attachments.AttachmentHost
import io.jeph.apollo.control.ControlHost
import io.jeph.apollo.headset.HeadsetHost
import io.jeph.apollo.keyboard.KeyboardHost
import io.jeph.apollo.live.LiveHost
import io.jeph.apollo.network.LocalNetworkHost
import io.jeph.apollo.pilot.PilotHost
import io.jeph.apollo.sending.SendingHost
import io.jeph.apollo.share.ShareHost
import io.jeph.apollo.voice.VoiceWaveformHost
import java.util.concurrent.Executors

open class ApolloApplication : Application() {
    internal var chatEngine: FlutterEngine? = null
    internal var detachChat: (() -> Unit)? = null
    internal var bubbleWindow: BubbleWindow? = null
    internal var frameworkHandlesBack = false
    internal val attachments by lazy { AttachmentHost(this, Executors.newSingleThreadExecutor()) }
    internal val shares by lazy { ShareHost(this, Executors.newSingleThreadExecutor()) }
    internal val assistant by lazy { AssistantHost(this) }
    internal val control by lazy { ControlHost(this) }
    internal val live by lazy { LiveHost(this, ::headset) }
    internal val pilot by lazy { PilotHost(this) }
    internal val headset by lazy { HeadsetHost(this) }
    private val keyboard by lazy { KeyboardHost(this) }
    private val localNetwork by lazy { LocalNetworkHost(this) }
    private val sending by lazy { SendingHost(this) }
    private val voice by lazy { VoiceWaveformHost(Executors.newSingleThreadExecutor()) }
    val overlayPreferences by lazy {
        OverlayPreferences(this).also {
            it.onBubbleChanged = {
                if (it.activityVisible) control.end()
                assistant.bubble.refresh()
            }
        }
    }

    internal fun engine(): FlutterEngine = chatEngine ?: FlutterEngine(this).also {
        chatEngine = it
        // LiveService owns the audio mode, focus and output. WebRTC would fight it.
        AudioSwitchManager.setAudioSessionManagementEnabled(false)
        attachments.attach(it.dartExecutor.binaryMessenger)
        shares.attach(it.dartExecutor.binaryMessenger)
        assistant.attach(it.dartExecutor.binaryMessenger)
        control.attach(it.dartExecutor.binaryMessenger)
        live.attach(it)
        pilot.attach(it.dartExecutor.binaryMessenger)
        headset.attach(it.dartExecutor.binaryMessenger)
        keyboard.attach(it.dartExecutor.binaryMessenger)
        localNetwork.attach(it.dartExecutor.binaryMessenger)
        voice.attach(it.dartExecutor.binaryMessenger)
        sending.attach(it.dartExecutor.binaryMessenger)
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        keyboard.update(newConfig)
    }

    internal fun claimEngine(): FlutterEngine {
        vacateEngine()
        return engine()
    }

    internal fun vacateEngine() {
        detachChat?.invoke()
        disposeWindows()
    }

    internal fun disposeWindows() {
        bubbleWindow?.dispose()
        assistant.sheet?.dispose()
    }

    internal fun releaseEngine() {
        if (detachChat != null || bubbleWindow != null) return
        if (assistant.sheet != null || assistant.bubble.holdsChat || headset.isOn) return
        shares.detach()
        assistant.detach()
        control.detach()
        live.detach()
        pilot.detach()
        headset.detach()
        keyboard.detach()
        localNetwork.detach()
        sending.stop()
        chatEngine?.destroy()
        chatEngine = null
        frameworkHandlesBack = false
    }
}

internal enum class BubbleStatus { IDLE, WORKING, UNREAD }

internal data class BubbleFace(
    val id: String?,
    val title: String,
    val glyph: String,
    val color: Int? = null,
    val status: BubbleStatus = BubbleStatus.IDLE
) {
    fun fill(dark: Boolean, launcher: Int) = when (id) {
        "" -> launcher
        null -> if (dark) 0xff2b2c3f.toInt() else 0xffdce0e8.toInt()
        else -> requireNotNull(color)
    }

    fun ink(dark: Boolean) = when {
        id != null -> 0xff4c4f69.toInt()
        dark -> 0xffa6adc8.toInt()
        else -> 0xff6c6f85.toInt()
    }

    fun name(context: Context) = if (id == "") "${context.agentName} conversations" else title

    companion object {
        const val GLYPH_SIZE = 32f
        val LAUNCHER = BubbleFace("", "", "")
        val NEW_CHAT = BubbleFace(null, "New conversation", "")
    }
}

private const val REPLY_PREFIX = "reply."

class OverlayPreferences(context: Context) : SharedPreferences.OnSharedPreferenceChangeListener {
    private val preferences = context.getSharedPreferences("apollo.bubbles", Context.MODE_PRIVATE)
    private val pending = preferences.all.keys.filter { it.startsWith(REPLY_PREFIX) }
        .mapTo(mutableSetOf()) { it.removePrefix(REPLY_PREFIX) }
    private var unread = preferences.getStringSet("chats", emptySet()).orEmpty()
    private var inbox = preferences.getInt("inbox", 0)

    init {
        preferences.registerOnSharedPreferenceChangeListener(this)
    }

    var enabled: Boolean
        get() = preferences.getBoolean("enabled", false)
        set(value) {
            preferences.edit { putBoolean("enabled", value) }
        }

    internal var synced = false
    val count get() = inbox + unread.size + pending.count { it !in unread }

    override fun onSharedPreferenceChanged(prefs: SharedPreferences, key: String?) {
        if (key == null || !key.startsWith(REPLY_PREFIX) || !prefs.contains(key)) return
        val id = key.removePrefix(REPLY_PREFIX)
        if (!enabled || synced || id in unread) {
            prefs.edit { remove(key) }
            return
        }
        if (pending.add(id)) {
            val _ = refreshBubble?.invoke()
        }
    }

    internal fun pendingReply(id: String) = id in pending

    internal fun updateUnread(
        chats: Set<String>,
        inboxCount: Int,
        reading: String?,
        synced: Boolean
    ) {
        this.synced = synced
        if (unread == chats && inbox == inboxCount && pending.isEmpty()) return
        preferences.edit {
            if (unread != chats) putStringSet("chats", chats)
            if (inbox != inboxCount) putInt("inbox", inboxCount)
            unread = chats
            inbox = inboxCount
            pending.removeAll { id ->
                val acknowledged = synced || id == reading || id in chats
                if (acknowledged) remove(REPLY_PREFIX + id)
                acknowledged
            }
        }
    }

    var expanded = false
    var activityVisible = false
        private set
    internal var refreshBubble: (() -> DockedBubble?)? = null
    internal var onBubbleChanged: (() -> Unit)? = null
    internal var collapsedBubble: DockedBubble? = null
    internal val dock = DockPlace(rightEdge = true, verticalPosition = 0.47f)

    /** The chats open out of their bubble from here on the screen. */
    internal val dockAnchor by lazy { PointF() }
    internal var threads = emptyList<BubbleFace>()
    internal var front = BubbleFace.LAUNCHER
    internal var collapseTarget: String? = null
    internal var dark = false
    internal var scrim = 0
    var onDisabled: (() -> Unit)? = null

    internal fun updateActivityVisibility(visible: Boolean): DockedBubble? {
        if (activityVisible == visible) return null
        activityVisible = visible
        return refreshBubble?.invoke().also { onBubbleChanged?.invoke() }
    }

    fun disable() {
        preferences.edit { clear() }
        pending.clear()
        synced = false
        unread = emptySet()
        inbox = 0
        threads = emptyList()
        front = BubbleFace.LAUNCHER
        collapseTarget = null
        onDisabled?.invoke()
    }
}
