package io.jeph.apollo.share

import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.os.Bundle
import android.provider.Settings
import android.view.View
import io.jeph.apollo.MainActivity
import io.jeph.apollo.overlay.ApolloApplication

class ShareActivity : Activity() {
    private val app get() = application as ApolloApplication

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (intent.action !in SHARE_ACTIONS ||
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        ) {
            finish()
            return
        }
        app.shares.prepare(intent) { batch ->
            if (isFinishing || isDestroyed) {
                app.shares.discard(batch)
                return@prepare
            }
            val destination = bubbleDestination()
            app.shares.enqueue(batch, useCurrent = destination == Destination.CURRENT)
            if (destination == Destination.APP) {
                startActivity(
                    Intent.makeMainActivity(ComponentName(this, MainActivity::class.java))
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
            } else {
                app.shares.deliver()
            }
            finish()
        }
    }

    private fun bubbleDestination(): Destination {
        val preferences = app.overlayPreferences
        val dock = preferences.collapsedBubble
        return when {
            !preferences.enabled || !Settings.canDrawOverlays(this) -> Destination.APP
            app.bubbleWindow?.visible == true -> Destination.CURRENT
            preferences.expanded || dock?.isShown != true -> Destination.APP
            dock.windowVisibility != View.VISIBLE -> Destination.APP
            dock.performClick() && preferences.expanded -> Destination.NEW
            else -> Destination.APP
        }
    }

    private enum class Destination { APP, NEW, CURRENT }
}

private val SHARE_ACTIONS = setOf(
    Intent.ACTION_SEND,
    Intent.ACTION_SEND_MULTIPLE,
    Intent.ACTION_PROCESS_TEXT
)
