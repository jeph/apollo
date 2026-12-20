package io.jeph.apollo.share

import android.content.Intent
import android.net.Uri
import androidx.core.content.IntentCompat

internal data class ShareRequest(val text: String?, val uris: List<String>)

internal fun Intent.shareRequest(): ShareRequest {
    if (action == Intent.ACTION_PROCESS_TEXT) {
        return parseShare(getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)?.toString())
    }
    val streams = mutableListOf<String>()
    for (value in extraStreams()) {
        if (value !is Uri) throw ShareFailure()
        streams += value.toString()
    }
    val texts = linkedSetOf<String>()
    val text = getCharSequenceExtra(Intent.EXTRA_TEXT)
    if (text != null) {
        texts += text.toString()
    } else if (action == Intent.ACTION_SEND_MULTIPLE) {
        getCharSequenceArrayListExtra(Intent.EXTRA_TEXT)?.forEach { texts += it.toString() }
    }
    clipData?.let { clip ->
        for (index in 0 until clip.itemCount) {
            val item = clip.getItemAt(index)
            item.uri?.let { streams += it.toString() }
            item.text?.let { texts += it.toString() }
        }
    }
    return parseShare(
        texts.joinToString("\n"),
        streams,
        uriList = type.equals("text/uri-list", ignoreCase = true)
    )
}

private fun Intent.extraStreams(): List<*> {
    val key = Intent.EXTRA_STREAM
    return when {
        !hasExtra(key) -> emptyList<Uri>()

        action == Intent.ACTION_SEND ->
            listOf(IntentCompat.getParcelableExtra(this, key, Uri::class.java))

        else -> IntentCompat.getParcelableArrayListExtra(this, key, Uri::class.java)
            ?: IntentCompat.getParcelableArrayExtra(this, key, Uri::class.java)?.asList()
            ?: throw ShareFailure()
    }
}

internal fun parseShare(
    text: String?,
    streams: List<String> = emptyList(),
    uriList: Boolean = false
): ShareRequest {
    val files = linkedSetOf<String>()
    val links = linkedSetOf<String>()

    fun addUri(value: String) {
        when {
            value.startsWith("content://", ignoreCase = true) ->
                files += "content://" + value.substringAfter("://")

            value.startsWith("https://", true) || value.startsWith("http://", true) ->
                links += value

            else -> throw ShareFailure()
        }
    }
    streams.forEach(::addUri)
    if (uriList) {
        text.orEmpty().lineSequence().map(String::trim)
            .filter { it.isNotEmpty() && !it.startsWith('#') }
            .forEach(::addUri)
    } else if (!text.isNullOrBlank()) {
        links += text
    }
    if (links.isEmpty() && files.isEmpty()) throw ShareFailure("There’s nothing to share.")
    return ShareRequest(links.joinToString("\n").ifEmpty { null }, files.toList())
}
