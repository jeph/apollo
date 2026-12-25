package io.jeph.apollo.live.screen

import io.jeph.apollo.assistant.PictureArea
import io.jeph.apollo.assistant.PictureSize
import kotlin.random.Random

internal val PORTRAIT = PictureSize(720, 1600)

/** A white screen in picture pixels. Later layers are drawn above earlier ones. */
internal class DrawnScreen(private val layers: List<Layer> = emptyList()) {
    class Layer(val area: PictureArea, val brightnessAt: (x: Int, y: Int) -> Int)

    fun with(area: PictureArea, brightnessAt: (x: Int, y: Int) -> Int) =
        DrawnScreen(layers + Layer(area, brightnessAt))

    /** Lines of made-up letters. [scrolled] pixels of them have left at the top. */
    fun withText(area: PictureArea, scrolled: Int = 0) = with(area) { x, y ->
        val line = (y - area.top + scrolled) / LINE_HEIGHT
        val inLine = (y - area.top + scrolled) % LINE_HEIGHT
        val letter = Random((line * 97 + x / LETTER_WIDTH) * 97 + inLine / STROKE * 7 + x / STROKE)
        if (inLine < LETTER_HEIGHT && letter.nextInt(5) < 2) BLACK else WHITE
    }

    fun sample(covers: List<PictureArea> = emptyList(), size: PictureSize = PORTRAIT) =
        ScreenSample.of(size, covers) { x, y ->
            layers.lastOrNull {
                x in it.area.left until it.area.right && y in it.area.top until it.area.bottom
            }?.brightnessAt?.invoke(x, y) ?: WHITE
        }

    companion object {
        const val BLACK = 0
        const val WHITE = 255
        const val LINE_HEIGHT = 40
        private const val LETTER_HEIGHT = 20
        private const val LETTER_WIDTH = 12
        private const val STROKE = 4
    }
}
