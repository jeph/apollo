package io.jeph.apollo.drawing

/** Notes the colour of each thing it is told to draw. */
internal class NotedPen : Pen {
    val colors = mutableListOf<Int>()
    val gradients = mutableListOf<Gradient>()
    val shades = mutableListOf<Shade>()
    val redrawn = mutableListOf<String>()
    val shown = mutableListOf<String>()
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

    override fun shade(program: Program, left: Float, top: Float, right: Float, bottom: Float) {
        shades += Shade((program as NotedProgram).name, left, top, right, bottom)
    }

    override fun redraw(picture: Picture, width: Int, height: Int) {
        (picture as NotedPicture).isLost = false
        redrawn += picture.name
    }

    override fun picture(picture: Picture) {
        check(!picture.isLost) { "${(picture as NotedPicture).name} is lost." }
        shown += (picture as NotedPicture).name
    }

    private fun note(color: Int) {
        colors += color
    }

    private fun note(gradient: Gradient) {
        gradients += gradient
    }
}

internal data class Shade(
    val program: String,
    val left: Float,
    val top: Float,
    val right: Float,
    val bottom: Float
)

internal class NotedPicture(val name: String) : Picture {
    override var isLost = true
    var matrix: FloatArray? = null
        private set

    override fun recolor(matrix: FloatArray?) {
        this.matrix = matrix
    }
}

internal class NotedProgram(val name: String) : Program {
    val values = mutableMapOf<Uniform, List<Float>>()

    override fun set(uniform: Uniform, value: Float) = note(uniform, value)

    override fun set(uniform: Uniform, x: Float, y: Float) = note(uniform, x, y)

    override fun set(uniform: Uniform, x: Float, y: Float, z: Float) = note(uniform, x, y, z)

    override fun set(uniform: Uniform, values: FloatArray) = note(uniform, *values)

    private fun note(uniform: Uniform, vararg numbers: Float) {
        check(numbers.size == uniform.size * uniform.count) {
            "$uniform takes ${uniform.size * uniform.count} numbers, not ${numbers.size}."
        }
        values[uniform] = numbers.toList()
    }
}

internal class NotedStudio : Studio {
    val programs = mutableMapOf<String, NotedProgram>()
    val pictures = mutableMapOf<String, NotedPicture>()

    override fun program(name: String) = NotedProgram(name).also { programs[name] = it }

    override fun picture(program: Program, blend: Blend): NotedPicture {
        val name = (program as NotedProgram).name
        return NotedPicture(name).also { pictures[name] = it }
    }

    override fun path(build: PathBuilder.() -> Unit) = object : Path {}

    override fun forget(path: Path) = Unit

    override fun icon(side: Float, lineWidth: Float, build: PathBuilder.() -> Unit) =
        object : Icon {}

    override fun linear(fromX: Float, fromY: Float, toX: Float, toY: Float, from: Int, to: Int) =
        object : Gradient {}

    override fun radial(radius: Float, from: Int, to: Int) = object : Gradient {}
}
