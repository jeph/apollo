package io.jeph.apollo.speech

import android.content.Context
import android.os.Build
import android.os.LocaleList
import android.speech.ModelDownloadListener
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.SpeechRecognizer
import androidx.annotation.RequiresApi
import java.util.Locale

private const val STATUS_TIMEOUT_MS = 5000L

internal enum class Recognition { READY, DOWNLOAD, UNSUPPORTED }

internal data class LanguageStatus(val recognition: Recognition, val tag: String)

internal fun languageStatus(
    device: Locale,
    installed: List<String>,
    downloadable: List<String>
): LanguageStatus {
    val tag = (installed + downloadable)
        .filter { it.recognitionLocale().language == device.language }
        .maxWithOrNull(
            compareBy(
                { it.recognitionLocale().country == device.country },
                { it.recognitionLocale().script == device.script }
            )
        )
    return when (tag) {
        null -> LanguageStatus(Recognition.UNSUPPORTED, device.toLanguageTag())
        in installed -> LanguageStatus(Recognition.READY, tag)
        else -> LanguageStatus(Recognition.DOWNLOAD, tag)
    }
}

internal fun deviceLanguage(): Locale =
    Locale.Builder().setLocale(LocaleList.getDefault()[0]).clearExtensions().build()

private fun String.recognitionLocale(): Locale = Locale.forLanguageTag(replace("cmn-", "zh-"))

internal class RecognitionLanguage(
    private val context: Context,
    private val connection: RecognizerConnection,
    private val schedule: Schedule
) : LanguagePacks {
    override fun status(reply: (LanguageStatus) -> Unit) {
        val tag = deviceLanguage().toLanguageTag()
        val unsupported = LanguageStatus(Recognition.UNSUPPORTED, tag)
        when {
            !connection.available -> reply(unsupported)

            Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ->
                reply(LanguageStatus(Recognition.READY, tag))

            else -> {
                val replyOnce = replyWithin(STATUS_TIMEOUT_MS, schedule, unsupported, reply)
                check(replyOnce) {
                    connection.close()
                    check(replyOnce) { replyOnce(unsupported) }
                }
            }
        }
    }

    override fun download(tag: String, listener: LanguagePacks.Listener) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return listener.ended()
        val recognizer = connection.open()
        val intent = recognitionIntent(tag)
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            recognizer.triggerModelDownload(intent)
            listener.ended()
        } else {
            recognizer.triggerModelDownload(intent, context.mainExecutor, DownloadEvents(listener))
        }
    }

    @RequiresApi(Build.VERSION_CODES.TIRAMISU)
    private fun check(reply: (LanguageStatus) -> Unit, disconnected: () -> Unit) {
        val device = deviceLanguage()
        val tag = device.toLanguageTag()
        val callback = object : RecognitionSupportCallback {
            override fun onSupportResult(support: RecognitionSupport) = reply(
                languageStatus(
                    device,
                    support.installedOnDeviceLanguages,
                    support.pendingOnDeviceLanguages + support.supportedOnDeviceLanguages
                )
            )

            override fun onError(error: Int) = when (error) {
                SpeechRecognizer.ERROR_SERVER_DISCONNECTED -> disconnected()
                else -> reply(LanguageStatus(Recognition.READY, tag))
            }
        }
        connection.open()
            .checkRecognitionSupport(recognitionIntent(tag), context.mainExecutor, callback)
    }
}

@RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
private class DownloadEvents(private val listener: LanguagePacks.Listener) : ModelDownloadListener {
    override fun onProgress(completedPercent: Int) = listener.progress()

    override fun onSuccess() = listener.ended()

    override fun onScheduled() = listener.ended()

    override fun onError(error: Int) = listener.ended()
}
