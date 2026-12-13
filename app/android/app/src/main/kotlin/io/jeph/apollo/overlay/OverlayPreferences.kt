package io.jeph.apollo.overlay

import android.app.Application
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.PointF
import android.icu.text.BreakIterator
import io.flutter.embedding.engine.FlutterEngine
import io.jeph.apollo.BubbleActivity
import io.jeph.apollo.updates.createUpdater

class ApolloApplication : Application() {
    internal val updater by lazy { createUpdater(this) }
    internal var chatEngine: FlutterEngine? = null
    internal var chatHosts = 0
    internal var frameworkHandlesBack = false
    val overlayPreferences by lazy { OverlayPreferences(this) }
}

internal enum class BubbleStatus { IDLE, WORKING, UNREAD }

internal data class BubbleFace(
    val id: String?,
    val title: String,
    val status: BubbleStatus = BubbleStatus.IDLE,
) {
    val glyph by lazy {
        when (id) {
            "" -> ""
            null -> "+"
            else -> {
                val characters = BreakIterator.getCharacterInstance()
                characters.setText(title)
                title.substring(0, characters.next()).uppercase()
            }
        }
    }

    val textSize get() = if (id == null) 34f else 24f

    fun fill(dark: Boolean, launcher: Int) = when (id) {
        "" -> launcher
        null -> if (dark) 0xff2b2c3f.toInt() else 0xffdce0e8.toInt()
        else -> if (dark) 0xff45475a.toInt() else 0xff4c4f69.toInt()
    }

    fun ink(dark: Boolean) = if (id == null) {
        if (dark) 0xffa6adc8.toInt() else 0xff6c6f85.toInt()
    } else {
        if (dark) 0xffcdd6f4.toInt() else 0xffeff1f5.toInt()
    }

    companion object {
        val LAUNCHER = BubbleFace("", "Apollo conversations")
        val NEW_CHAT = BubbleFace(null, "New conversation")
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
            preferences.edit().putBoolean("enabled", value).apply()
        }

    internal var synced = false
    val count get() = inbox + unread.size + pending.count { it !in unread }

    override fun onSharedPreferenceChanged(prefs: SharedPreferences, key: String?) {
        if (key == null || !key.startsWith(REPLY_PREFIX) || !prefs.contains(key)) return
        val id = key.removePrefix(REPLY_PREFIX)
        if (!enabled || synced || id in unread) {
            prefs.edit().remove(key).apply()
            return
        }
        if (pending.add(id)) refreshBubble?.invoke()
    }

    internal fun pendingReply(id: String) = id in pending

    internal fun updateUnread(
        chats: Set<String>,
        inboxCount: Int,
        reading: String?,
        synced: Boolean,
    ) {
        this.synced = synced
        if (unread == chats && inbox == inboxCount && pending.isEmpty()) return
        val edit = preferences.edit()
        if (unread != chats) edit.putStringSet("chats", chats)
        if (inbox != inboxCount) edit.putInt("inbox", inboxCount)
        unread = chats
        inbox = inboxCount
        pending.removeAll { id ->
            val acknowledged = synced || id == reading || id in chats
            if (acknowledged) edit.remove(REPLY_PREFIX + id)
            acknowledged
        }
        edit.apply()
    }

    var expanded = false
    var activityVisible = false
        private set
    internal var refreshBubble: (() -> CollapsedBubble?)? = null
    val anchor = PointF()
    var rightEdge = true
    var verticalPosition = 0.47f
    internal var threads = emptyList<BubbleFace>()
    internal var front = BubbleFace.LAUNCHER
    internal var dark = false
    internal var scrim = 0
    var onDisabled: (() -> Unit)? = null

    internal fun updateActivityVisibility(visible: Boolean): CollapsedBubble? {
        if (activityVisible == visible) return null
        activityVisible = visible
        return refreshBubble?.invoke()
    }

    fun disable() {
        preferences.edit().clear().apply()
        pending.clear()
        synced = false
        unread = emptySet()
        inbox = 0
        threads = emptyList()
        front = BubbleFace.LAUNCHER
        onDisabled?.invoke()
    }
}

fun openOverlay(context: Context) {
    context.startActivity(
        Intent(context, BubbleActivity::class.java)
            .addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_NO_ANIMATION,
            ),
    )
}
