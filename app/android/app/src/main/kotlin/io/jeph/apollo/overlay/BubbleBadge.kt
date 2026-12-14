package io.jeph.apollo.overlay

import android.graphics.Color

internal const val BADGE_TEXT_SIZE = 12.5f
internal const val BADGE_HEIGHT = 24
internal const val BADGE_PADDING = 7
internal const val BADGE_RADIUS = BADGE_HEIGHT / 2
internal const val BADGE_OVERHANG = 4
private const val MAX_BADGE_COUNT = 99

internal fun badgeText(unread: Int) =
    if (unread > MAX_BADGE_COUNT) "$MAX_BADGE_COUNT+" else unread.toString()

internal fun badgeFill(dark: Boolean) = if (dark) 0xffcba6f7.toInt() else 0xff8839ef.toInt()

internal fun badgeInk(dark: Boolean) = if (dark) 0xff11111b.toInt() else Color.WHITE
