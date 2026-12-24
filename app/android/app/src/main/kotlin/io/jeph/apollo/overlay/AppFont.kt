package io.jeph.apollo.overlay

import android.graphics.Rect
import android.graphics.Typeface
import android.widget.TextView
import androidx.core.view.updatePaddingRelative

private const val FONTS = "flutter_assets/assets/fonts"

/** Call it once per view, after its text size is set. */
internal fun TextView.useAppFont(weight: String) {
    typeface = Typeface.createFromAsset(context.assets, "$FONTS/PlusJakartaSans-$weight.ttf")
    includeFontPadding = false
    centreCapitals()
}

internal fun TextView.useCodeFont() {
    typeface = Typeface.createFromAsset(context.assets, "$FONTS/GeistMono-Regular.ttf")
}

/** The font has more room above its capitals than below, so they would sit below the middle. */
private fun TextView.centreCapitals() {
    val capital = Rect().also { paint.getTextBounds("H", 0, 1, it) }
    val line = paint.fontMetricsInt
    val uneven = capital.top - line.ascent - line.descent
    updatePaddingRelative(bottom = paddingBottom + uneven)
    // An icon is centred already, so it must not move up with the text.
    compoundDrawablesRelative.filterNotNull().forEach { icon ->
        icon.bounds = icon.copyBounds().apply { offset(0, uneven / 2) }
    }
}
