package io.jeph.apollo.overlay

import android.graphics.Typeface
import android.widget.TextView

private const val FONTS = "flutter_assets/assets/fonts/PlusJakartaSans"

internal fun TextView.useAppFont(weight: String) {
    typeface = Typeface.createFromAsset(context.assets, "$FONTS-$weight.ttf")
}
