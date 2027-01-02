package io.jeph.apollo.control

import kotlinx.cinterop.BetaInteropApi
import platform.Foundation.NSString
import platform.Foundation.create
import platform.Foundation.decomposedStringWithCompatibilityMapping

@OptIn(BetaInteropApi::class)
internal actual fun decomposed(text: String): String =
    NSString.create(string = text).decomposedStringWithCompatibilityMapping
