package io.jeph.apollo.assistant

import android.content.Context
import android.graphics.Typeface
import android.view.View
import android.view.animation.DecelerateInterpolator
import android.widget.TextView
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat.Type
import androidx.core.view.doOnLayout
import io.jeph.apollo.R
import io.jeph.apollo.overlay.HomeSwipeLayout

private const val FONTS = "flutter_assets/assets/fonts/PlusJakartaSans"
private const val RISE_MS = 280L

internal abstract class LockedPanel(context: Context) : HomeSwipeLayout(context) {
    private val card: View
    private val maxWidth = resources.getDimensionPixelSize(R.dimen.assistant_panel_max_width)

    init {
        inflate(context, R.layout.assistant_locked, this)
        card = findViewById(R.id.assistant_locked_card)
        // Taps beside the buttons must not reach the outside view, which closes the panel.
        card.isClickable = true
        card.isFocusable = false
        ViewCompat.setAccessibilityPaneTitle(
            card,
            context.getString(R.string.assistant_locked_title)
        )
        ViewCompat.setScreenReaderFocusable(findViewById(R.id.assistant_locked_message), true)
        useFont(R.id.assistant_locked_title, "SemiBold")
        useFont(R.id.assistant_locked_detail, "Regular")
        useFont(R.id.assistant_locked_unlock, "SemiBold")
        findViewById<View>(R.id.assistant_locked_unlock).setOnClickListener { onUnlock() }
        findViewById<View>(R.id.assistant_locked_close).setOnClickListener { onClose() }
        findViewById<View>(R.id.assistant_locked_outside).setOnClickListener { onClose() }
        ViewCompat.setOnApplyWindowInsetsListener(this) { _, insets ->
            val safe = insets.getInsets(Type.systemBars() or Type.displayCutout())
            setPadding(safe.left, safe.top, safe.right, safe.bottom)
            insets
        }
    }

    abstract fun onUnlock()

    abstract fun onClose()

    private fun useFont(id: Int, weight: String) {
        findViewById<TextView>(id).typeface =
            Typeface.createFromAsset(context.assets, "$FONTS-$weight.ttf")
    }

    fun rise() {
        card.alpha = 0f
        card.doOnLayout {
            it.translationY = it.height.toFloat()
            it.animate().alpha(1f).translationY(0f).setDuration(RISE_MS)
                .setInterpolator(DecelerateInterpolator()).start()
        }
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val margins = card.layoutParams as LayoutParams
        val room = MeasureSpec.getSize(widthMeasureSpec) - paddingLeft - paddingRight -
            margins.leftMargin - margins.rightMargin
        margins.width = minOf(room, maxWidth)
        super.onMeasure(widthMeasureSpec, heightMeasureSpec)
    }

    override fun onHomeSwipe() = onClose()
}
