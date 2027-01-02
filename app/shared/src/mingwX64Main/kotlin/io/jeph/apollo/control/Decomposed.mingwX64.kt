package io.jeph.apollo.control

import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.allocArray
import kotlinx.cinterop.memScoped
import kotlinx.cinterop.toKStringFromUtf16
import platform.windows.NormalizationKD
import platform.windows.NormalizeString
import platform.windows.WCHARVar

@OptIn(ExperimentalForeignApi::class)
internal actual fun decomposed(text: String): String = memScoped {
    val room = NormalizeString(NormalizationKD, text, -1, null, 0)
    if (room <= 0) return text
    val buffer = allocArray<WCHARVar>(room + 1)
    val length = NormalizeString(NormalizationKD, text, -1, buffer, room)
    if (length > 0) buffer.toKStringFromUtf16() else text
}
