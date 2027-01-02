package io.jeph.apollo.drawing

/**
 * The steps that its [pen] draws, for Flutter to play in `drawing_player.dart`. What its [studio]
 * makes is part of them, so each recording has to be played once, and in order.
 */
class Recording {
    /** Only the first [size] are steps. They stay until [startAgain]. */
    var steps = FloatArray(FIRST_SIZE)
        private set
    var size = 0
        private set
    val pen: Pen = RecordingPen(this)
    val inkPen: InkPen = RecordingInkPen(this)
    val studio: Studio = RecordingStudio(this)
    val writer: Writer get() = words
    internal val words = RecordingWriter(this)

    /** The names of the shaders. The steps have their places in this list. */
    val programs: List<String> field = mutableListOf<String>()
    private val pictures = mutableListOf<RecordedPicture>()
    private var made = 0

    /** Forgets pictures that nobody has shown for a while, such as those of an old hat. */
    fun startAgain() {
        size = 0
        pictures.removeAll { it.isForgotten() }
    }

    internal fun nextNumber() = (made++).toFloat()

    internal fun program(name: String): Int {
        if (name !in programs) programs += name
        return programs.indexOf(name)
    }

    internal fun keep(picture: RecordedPicture) {
        if (picture !in pictures) pictures += picture
    }

    private fun RecordedPicture.isForgotten(): Boolean {
        if (!isUnseen()) return false
        forget(number)
        return true
    }

    internal fun add(step: Step) = add(step.ordinal.toFloat())

    internal fun add(x: Float, y: Float) {
        add(x)
        add(y)
    }

    /** A float can't hold a whole colour exactly. */
    internal fun add(color: Int) = add(color.upperHalf, color.lowerHalf)

    internal fun add(value: Float) {
        if (size == steps.size) steps = steps.copyOf(2 * size)
        steps[size++] = value
    }

    internal fun add(values: FloatArray) {
        for (value in values) add(value)
    }

    /** Adds how many numbers [build] adds, and then those. */
    internal inline fun addCounted(build: () -> Unit) {
        val place = size
        add(0f)
        build()
        steps[place] = (size - place - 1).toFloat()
    }
}

internal val Int.upperHalf get() = (this ushr HALF).toFloat()
internal val Int.lowerHalf get() = (this and LOWER_HALF).toFloat()

internal fun Recording.forget(number: Float) {
    add(Step.FORGET)
    add(number)
}

/** Dart's `DrawingStep` has the same ones in the same order, and says what follows each. */
enum class Step {
    MAKE_PATH,
    MAKE_LINEAR,
    MAKE_RADIAL,
    FORGET,
    SAVE,
    RESTORE,
    TRANSLATE,
    SCALE,
    ROTATE,
    SHADE,
    RECTANGLE,
    ROUNDED_RECTANGLE,
    CIRCLE,
    PATH,
    LINE,
    WORDS,
    REDRAW,
    PICTURE
}

/** Dart has the same ones in the same order. */
enum class PathPart { MOVE, LINE, QUADRATIC, CONIC, CLOSE }

private const val FIRST_SIZE = 1024
private const val HALF = 16
private const val LOWER_HALF = 0xFFFF
