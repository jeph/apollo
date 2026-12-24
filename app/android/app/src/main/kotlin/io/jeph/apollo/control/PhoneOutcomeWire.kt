package io.jeph.apollo.control

import io.flutter.plugin.common.MethodChannel

private const val MAX_DETAIL_LENGTH = 500

/** Dart takes an answer without all of its keys for a failure, and Hermes might then try again. */
internal fun MethodChannel.Result.send(outcome: PhoneOutcome) = when (outcome) {
    is PhoneOutcome.Done -> success(
        mapOf(
            "app" to outcome.screen?.app,
            "target" to outcome.target,
            "elements" to outcome.screen?.elements
        )
    )

    is PhoneOutcome.Refused -> error(
        outcome.error.name.lowercase(),
        outcome.detail,
        mapOf(
            "app" to outcome.screen?.app,
            "elements" to outcome.screen?.elements,
            "detail" to cleaned(outcome.detail, MAX_DETAIL_LENGTH)
        )
    )
}

internal fun ScreenDescription.toMap() = mapOf("app" to app, "elements" to elements)

internal fun ControlledApp.toMap() = mapOf("package" to packageName, "label" to label)
