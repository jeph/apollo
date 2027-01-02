package io.jeph.apollo.drawing

internal class RecordingStudio(private val to: Recording) : Studio {
    override fun path(build: PathBuilder.() -> Unit): Path = Recorded(to.nextNumber()).record(build)

    override fun forget(path: Path) = to.forget(path.number)

    override fun icon(side: Float, lineWidth: Float, build: PathBuilder.() -> Unit): Icon =
        Recorded(to.nextNumber(), side, lineWidth).record(build)

    override fun program(name: String): Program = RecordedProgram(name, to.program(name).toFloat())

    override fun picture(program: Program, blend: Blend): Picture =
        RecordedPicture(to.nextNumber(), program as RecordedProgram, blend)

    override fun linear(
        fromX: Float,
        fromY: Float,
        toX: Float,
        toY: Float,
        from: Int,
        to: Int
    ): Gradient = Recorded(this.to.nextNumber()).also {
        this.to.add(Step.MAKE_LINEAR)
        this.to.add(it.number)
        this.to.add(fromX, fromY)
        this.to.add(toX, toY)
        this.to.add(from)
        this.to.add(to)
    }

    override fun radial(radius: Float, from: Int, to: Int): Gradient =
        Recorded(this.to.nextNumber()).also {
            this.to.add(Step.MAKE_RADIAL)
            this.to.add(it.number, radius)
            this.to.add(from)
            this.to.add(to)
        }

    private fun Recorded.record(build: PathBuilder.() -> Unit) = apply {
        to.add(Step.MAKE_PATH)
        to.add(number)
        to.addCounted { RecordingPathBuilder(to).build() }
    }
}

/** Something that Flutter keeps under this number. Only an icon has a side and a line. */
internal class Recorded(val number: Float, val side: Float = 0f, val lineWidth: Float = 0f) :
    Path,
    Gradient,
    Icon

internal class RecordedProgram(val name: String, val number: Float) : Program {
    /** As long as the last value that was ever set needs it. The rest is 0 in Flutter too. */
    var values = FloatArray(0)
        private set

    override fun set(uniform: Uniform, value: Float) {
        makeRoom(uniform)
        values[uniform.offset] = value
    }

    override fun set(uniform: Uniform, x: Float, y: Float) {
        set(uniform, x)
        values[uniform.offset + 1] = y
    }

    override fun set(uniform: Uniform, x: Float, y: Float, z: Float) {
        set(uniform, x, y)
        values[uniform.offset + 2] = z
    }

    override fun set(uniform: Uniform, values: FloatArray) {
        makeRoom(uniform)
        for (index in values.indices) {
            val group = index / uniform.size
            this.values[uniform.offset + group * VECTOR + index % uniform.size] = values[index]
        }
    }

    private fun makeRoom(uniform: Uniform) {
        val end = uniform.offset + (uniform.count - 1) * VECTOR + uniform.size
        if (end > values.size) values = values.copyOf(end)
    }
}

internal class RecordedPicture(val number: Float, val program: RecordedProgram, val blend: Blend) :
    Picture {
    override var isLost = true
    var matrix: FloatArray? = null
        private set
    private var unseen = 0

    override fun recolor(matrix: FloatArray?) {
        this.matrix = matrix
    }

    fun showAgain() {
        unseen = 0
    }

    /** Counts a frame, and after enough of them without this picture, loses it. */
    fun isUnseen(): Boolean {
        isLost = unseen++ >= KEPT_FRAMES
        return isLost
    }
}

internal val Path.number get() = (this as Recorded).number
internal val Gradient.number get() = (this as Recorded).number

private class RecordingPathBuilder(private val to: Recording) : PathBuilder {
    override fun moveTo(x: Float, y: Float) {
        add(PathPart.MOVE)
        to.add(x, y)
    }

    override fun lineTo(x: Float, y: Float) {
        add(PathPart.LINE)
        to.add(x, y)
    }

    override fun quadTo(x1: Float, y1: Float, x: Float, y: Float) {
        add(PathPart.QUADRATIC)
        to.add(x1, y1)
        to.add(x, y)
    }

    override fun conicTo(x1: Float, y1: Float, x: Float, y: Float, weight: Float) {
        add(PathPart.CONIC)
        to.add(x1, y1)
        to.add(x, y)
        to.add(weight)
    }

    override fun close() = add(PathPart.CLOSE)

    private fun add(part: PathPart) = to.add(part.ordinal.toFloat())
}

/** The floats between two groups of a uniform. */
private const val VECTOR = 4

/** Long enough for a hat that flies out of sight and comes back. */
private const val KEPT_FRAMES = 120
