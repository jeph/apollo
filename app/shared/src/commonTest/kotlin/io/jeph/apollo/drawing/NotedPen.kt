package io.jeph.apollo.drawing

/** Notes the colour of each thing it is told to draw. */
internal class NotedPen : Pen {
    val colors = mutableListOf<Int>()
    val gradients = mutableListOf<Gradient>()
    var open = 0
        private set

    override fun save() {
        open++
    }

    override fun restore() {
        check(open-- > 0) { "Nothing was saved." }
    }

    override fun translate(x: Float, y: Float) = Unit

    override fun scale(x: Float, y: Float) = Unit

    override fun rotate(degrees: Float) = Unit

    override fun rectangle(left: Float, top: Float, right: Float, bottom: Float, color: Int) =
        note(color)

    override fun rectangle(
        left: Float,
        top: Float,
        right: Float,
        bottom: Float,
        gradient: Gradient
    ) = note(gradient)

    override fun circle(radius: Float, color: Int) = note(color)

    override fun circle(radius: Float, gradient: Gradient) = note(gradient)

    override fun shape(path: Path, color: Int, spread: Float) = note(color)

    override fun shape(path: Path, gradient: Gradient, spread: Float) = note(gradient)

    override fun icon(icon: Icon, side: Int, color: Int) = note(color)

    private fun note(color: Int) {
        colors += color
    }

    private fun note(gradient: Gradient) {
        gradients += gradient
    }
}

internal object EmptyStudio : Studio {
    override fun path(build: PathBuilder.() -> Unit) = object : Path {}

    override fun icon(side: Float, lineWidth: Float, build: PathBuilder.() -> Unit) =
        object : Icon {}

    override fun linear(fromX: Float, fromY: Float, toX: Float, toY: Float, from: Int, to: Int) =
        object : Gradient {}

    override fun radial(radius: Float, from: Int, to: Int) = object : Gradient {}
}
