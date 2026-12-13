package io.jeph.apollo.overlay

import android.app.Application
import android.content.Context
import android.content.Intent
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

data class BubbleThread(val id: String, val title: String) {
    val glyph by lazy {
        val characters = BreakIterator.getCharacterInstance()
        characters.setText(title)
        title.substring(0, characters.next()).uppercase()
    }
}

class OverlayPreferences(context: Context) {
    private val preferences = context.getSharedPreferences("apollo.bubbles", Context.MODE_PRIVATE)

    var enabled: Boolean
        get() = preferences.getBoolean("enabled", false)
        set(value) {
            preferences.edit().putBoolean("enabled", value).apply()
        }

    var count: Int
        get() = preferences.getInt("unread", 0)
        set(value) {
            preferences.edit().putInt("unread", value).apply()
        }

    var expanded = false
    var activityVisible = false
        set(value) {
            if (field == value) return
            field = value
            refreshBubble?.invoke()
        }
    var refreshBubble: (() -> Unit)? = null
    val anchor = PointF()
    var rightEdge = true
    var verticalPosition = 0.47f
    var threads = emptyList<BubbleThread>()
    var onDisabled: (() -> Unit)? = null

    fun disable() {
        enabled = false
        count = 0
        threads = emptyList()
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
