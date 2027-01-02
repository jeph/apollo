package io.jeph.apollo.drawing

/** Also draws lines and writes. */
interface InkPen : Pen {
    fun roundedRectangle(
        left: Float,
        top: Float,
        right: Float,
        bottom: Float,
        corner: Float,
        color: Int
    )

    /** Along the [path], with round ends and corners. */
    fun line(path: Path, width: Float, color: Int)

    /** With their top left corner at 0. */
    fun words(words: Words)
}
