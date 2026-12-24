package io.jeph.apollo.assistant

import android.content.Context
import androidx.core.content.edit
import io.jeph.apollo.overlay.DockPlace

private const val RIGHT_EDGE = "rightEdge"
private const val VERTICAL_POSITION = "verticalPosition"

internal class PreferencesLivePlaceStore(context: Context) : LivePlaceStore {
    private val preferences = context.getSharedPreferences("apollo.live", Context.MODE_PRIVATE)
    override val last
        get() = if (preferences.contains(RIGHT_EDGE)) {
            DockPlace(
                preferences.getBoolean(RIGHT_EDGE, true),
                preferences.getFloat(VERTICAL_POSITION, 0f)
            )
        } else {
            null
        }

    override fun save(place: DockPlace) = preferences.edit {
        putBoolean(RIGHT_EDGE, place.rightEdge)
        putFloat(VERTICAL_POSITION, place.verticalPosition)
    }
}
