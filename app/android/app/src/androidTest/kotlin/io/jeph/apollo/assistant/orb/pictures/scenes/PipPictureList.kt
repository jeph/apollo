package io.jeph.apollo.assistant.orb.pictures.scenes

import io.jeph.apollo.assistant.orb.OrbPlace
import io.jeph.apollo.assistant.orb.pip.hat.HAT_CHANGE_HEADROOM
import io.jeph.apollo.overlay.BUBBLE_DIAMETER
import org.json.JSONObject

/** What each picture shows, for `apollo-dev pip compare`. */
internal fun describePictures(): String = JSONObject(
    mapOf(
        "side" to PICTURE_SIDE,
        "diameter" to SEAT.diameter,
        "step_ms" to STEP_MILLIS,
        "scenes" to PIP_SCENES.map { scene ->
            mapOf(
                "name" to scene.name,
                "inputs" to scene.inputs(),
                "pictures_ms" to scene.times.mapKeys { scene.pictureName(it.key) }
            )
        }
    )
).toString(JSON_INDENT)

/** Not the density of the device, so that every device draws the same. */
private const val PIXELS_PER_DP = 2

/** With room for a hat that is thrown, to all sides of Pip. */
internal const val PICTURE_SIDE = 2 * HAT_CHANGE_HEADROOM * PIXELS_PER_DP
internal val SEAT =
    OrbPlace(PICTURE_SIDE / 2f, PICTURE_SIDE / 2f, BUBBLE_DIAMETER.toFloat() * PIXELS_PER_DP)
private const val JSON_INDENT = 1
