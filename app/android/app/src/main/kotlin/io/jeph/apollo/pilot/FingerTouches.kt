package io.jeph.apollo.pilot

import io.jeph.apollo.control.PicturePoint
import io.jeph.apollo.control.TouchManner

/** What a finger and the keyboard do on the phone. */
internal interface FingerTouches {
    /** All of them return null once it is done. */
    suspend fun touch(from: PicturePoint, to: PicturePoint, manner: TouchManner): Miss?

    /** Moves the content by that much and waits until it rests. */
    suspend fun scroll(at: PicturePoint, dx: Int, dy: Int): Miss?

    suspend fun type(text: String): Miss?

    suspend fun press(key: String, held: Set<String>): Miss?

    /** Waits until nothing on the screen moves any more. */
    suspend fun awaitRest()
}
