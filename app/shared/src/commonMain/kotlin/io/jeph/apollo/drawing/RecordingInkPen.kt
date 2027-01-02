package io.jeph.apollo.drawing

internal class RecordingInkPen(private val to: Recording) :
    InkPen,
    Pen by to.pen {
    override fun roundedRectangle(
        left: Float,
        top: Float,
        right: Float,
        bottom: Float,
        corner: Float,
        color: Int
    ) {
        to.add(Step.ROUNDED_RECTANGLE)
        to.add(left, top)
        to.add(right, bottom)
        to.add(corner)
        to.add(color)
    }

    override fun line(path: Path, width: Float, color: Int) {
        to.add(Step.LINE)
        to.add(path.number, width)
        to.addInk(color)
    }

    override fun words(words: Words) {
        to.add(Step.WORDS)
        to.add((words as RecordedWords).number)
    }
}
