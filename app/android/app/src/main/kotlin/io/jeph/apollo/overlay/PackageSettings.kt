package io.jeph.apollo.overlay

import android.content.Context
import android.content.Intent
import android.net.Uri

/** The screen of Android's settings for this app that [action] names. */
internal fun Context.packageSettings(action: String) =
    Intent(action, Uri.fromParts("package", packageName, null))
