package io.jeph.apollo.pilot

import kotlin.math.hypot

private const val DEFAULT_PEN = 4.0
private const val DEFAULT_MARKER = 20.0
private const val DEFAULT_ERASER = 16.0
private const val DEFAULT_TEXT = 26.0
private const val DEFAULT_PEN_COLOR = "red"
private const val DEFAULT_MARKER_COLOR = "yellow"
private const val MAX_MARKS = 500

internal data class InkPoint(val x: Double, val y: Double)

internal data class InkStep(val x: Step, val y: Step)

/** [tool] and [gesture] are Skydive's own names. */
internal data class InkCommand(
    val tool: String,
    val gesture: String?,
    val points: List<InkStep>,
    val color: String?,
    val size: Double?,
    val text: String?
)

internal sealed interface InkMark {
    data class Stroke(
        val points: List<InkPoint>,
        val color: String,
        val width: Double,
        val isMarker: Boolean
    ) : InkMark

    data class Text(
        val at: InkPoint,
        val text: String,
        val color: String?,
        val size: Double,
        val ground: String?
    ) : InkMark
}

/** What Skydive has drawn, in the pixels of its picture. */
internal class Ink {
    private data class Nib(val color: String?, val size: Double)

    private val nibs = mutableMapOf<String, Nib>()
    private var hand = InkPoint(0.0, 0.0)
    private var ground: String? = null
    private var open: OpenStroke? = null
    var marks = emptyList<InkMark>()
        private set

    private data class OpenStroke(val tool: String, val index: Int?)

    fun clear() {
        marks = emptyList()
        open = null
    }

    /** Returns false for what this can't draw. */
    fun draw(command: InkCommand): Boolean {
        if (open?.tool != command.tool) open = null
        val nib = nibOf(command)
        val path = command.points.map(::moveHand)
        return when {
            command.tool.startsWith("text") -> write(command.text.orEmpty(), nib)
            command.tool == "bg" && command.gesture == "on" -> true.also { ground = nib.color }
            command.tool == "bg" && command.gesture == "off" -> true.also { ground = null }
            command.tool.isDrawn -> stroke(command, nib, path)
            else -> false
        }
    }

    private fun moveHand(step: InkStep): InkPoint {
        fun Step.after(old: Double) = if (isRelative) old + value else value
        hand = InkPoint(step.x.after(hand.x), step.y.after(hand.y))
        return hand
    }

    private fun nibOf(command: InkCommand): Nib {
        val nib = nibs[command.tool] ?: command.tool.defaultNib
        return Nib(command.color ?: nib.color, command.size ?: nib.size)
            .also { nibs[command.tool] = it }
    }

    private val String.defaultNib
        get() = when {
            startsWith("text") -> Nib(null, DEFAULT_TEXT)
            this == "bg" -> Nib(DEFAULT_MARKER_COLOR, DEFAULT_MARKER)
            this == "eraser" -> Nib(null, DEFAULT_ERASER)
            else -> Nib(DEFAULT_PEN_COLOR, DEFAULT_PEN)
        }

    private val String.isDrawn get() = startsWith("pen") || this == "bg" || this == "eraser"

    private fun write(text: String, nib: Nib): Boolean {
        if (text.isBlank()) return true
        marks = marks.filterNot { it is InkMark.Text && it.at == hand }
        add(InkMark.Text(hand, text, nib.color, nib.size, ground))
        return true
    }

    private fun stroke(command: InkCommand, nib: Nib, path: List<InkPoint>): Boolean {
        when (command.gesture) {
            null, "stroke" -> begin(command.tool, nib, path)

            "down" -> open = begin(command.tool, nib, path.ifEmpty { listOf(hand) })

            "move", "hold" -> extend(nib, path)

            "lift" -> {
                extend(nib, path)
                open = null
            }

            else -> return false
        }
        return true
    }

    private fun begin(tool: String, nib: Nib, path: List<InkPoint>): OpenStroke {
        if (tool == "eraser") {
            erase(path, nib.size / 2)
            return OpenStroke(tool, null)
        }
        if (path.isNotEmpty()) {
            add(InkMark.Stroke(path, requireNotNull(nib.color), nib.size, tool == "bg"))
        }
        return OpenStroke(tool, marks.lastIndex)
    }

    private fun extend(nib: Nib, path: List<InkPoint>) {
        val stroke = open ?: return
        if (stroke.index == null) erase(path, nib.size / 2) else lengthen(stroke.index, path)
    }

    private fun lengthen(index: Int, path: List<InkPoint>) {
        val drawn = marks.getOrNull(index) as? InkMark.Stroke ?: return
        marks = marks.toMutableList().also { it[index] = drawn.copy(points = drawn.points + path) }
    }

    private fun add(mark: InkMark) {
        marks = (marks + mark).takeLast(MAX_MARKS)
    }

    private fun erase(path: List<InkPoint>, radius: Double) {
        val places = path.filledIn(radius)
        marks = marks.filterNot { mark -> places.any { mark.isTouchedBy(it, radius) } }
    }
}

/** The path with points no further than [gap] apart. */
private fun List<InkPoint>.filledIn(gap: Double): List<InkPoint> =
    take(1) + zipWithNext().flatMap { (from, to) ->
        val steps = (hypot(to.x - from.x, to.y - from.y) / gap).toInt() + 1
        (1..steps).map { step ->
            val share = step.toDouble() / steps
            InkPoint(from.x + (to.x - from.x) * share, from.y + (to.y - from.y) * share)
        }
    }

private fun InkMark.isTouchedBy(point: InkPoint, radius: Double): Boolean = when (this) {
    is InkMark.Stroke -> points.any {
        hypot(it.x - point.x, it.y - point.y) <= radius + width / 2
    }

    is InkMark.Text -> point.x >= at.x - radius && point.y in at.y - radius..at.y + size + radius
}
