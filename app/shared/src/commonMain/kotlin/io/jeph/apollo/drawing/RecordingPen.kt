package io.jeph.apollo.drawing

internal class RecordingPen(private val to: Recording) :
    Pen,
    Place by RecordingPlace(to) {
    override fun rectangle(left: Float, top: Float, right: Float, bottom: Float, color: Int) {
        to.addRectangle(left, top, right, bottom)
        to.addInk(color)
    }

    override fun rectangle(
        left: Float,
        top: Float,
        right: Float,
        bottom: Float,
        gradient: Gradient
    ) {
        to.addRectangle(left, top, right, bottom)
        to.addInk(gradient)
    }

    override fun circle(radius: Float, color: Int) {
        to.addCircle(radius)
        to.addInk(color)
    }

    override fun circle(radius: Float, gradient: Gradient) {
        to.addCircle(radius)
        to.addInk(gradient)
    }

    override fun shape(path: Path, color: Int, spread: Float) {
        to.add(Step.PATH)
        to.add(path.number, spread)
        to.addInk(color)
    }

    override fun shape(path: Path, gradient: Gradient, spread: Float) {
        to.add(Step.PATH)
        to.add(path.number, spread)
        to.addInk(gradient)
    }

    override fun icon(icon: Icon, side: Int, color: Int) {
        icon as Recorded
        saved {
            scale(side / icon.side, side / icon.side)
            translate(-icon.side / 2, -icon.side / 2)
            to.add(Step.LINE)
            to.add(icon.number, icon.lineWidth)
            to.addInk(color)
        }
    }

    override fun shade(program: Program, left: Float, top: Float, right: Float, bottom: Float) {
        program as RecordedProgram
        to.add(Step.SHADE)
        to.add(left, top)
        to.add(right, bottom)
        to.add(program)
    }

    override fun redraw(picture: Picture, width: Int, height: Int) {
        picture as RecordedPicture
        to.keep(picture)
        picture.isLost = false
        picture.showAgain()
        to.add(Step.REDRAW)
        to.add(picture.number, picture.blend.ordinal.toFloat())
        to.add(width.toFloat(), height.toFloat())
        to.add(picture.program)
    }

    override fun picture(picture: Picture) {
        picture as RecordedPicture
        check(!picture.isLost) { "Draw the picture of ${picture.program.name} again first" }
        picture.showAgain()
        to.add(Step.PICTURE)
        to.add(picture.number)
        val matrix = picture.matrix ?: return to.add(0f)
        to.add(1f)
        to.add(matrix)
    }
}

private class RecordingPlace(private val to: Recording) : Place {
    override fun save() = to.add(Step.SAVE)

    override fun restore() = to.add(Step.RESTORE)

    override fun translate(x: Float, y: Float) {
        to.add(Step.TRANSLATE)
        to.add(x, y)
    }

    override fun scale(x: Float, y: Float) {
        to.add(Step.SCALE)
        to.add(x, y)
    }

    override fun rotate(degrees: Float) {
        to.add(Step.ROTATE)
        to.add(degrees)
    }
}

private fun Recording.addRectangle(left: Float, top: Float, right: Float, bottom: Float) {
    add(Step.RECTANGLE)
    add(left, top)
    add(right, bottom)
}

private fun Recording.addCircle(radius: Float) {
    add(Step.CIRCLE)
    add(radius)
}

private fun Recording.add(program: RecordedProgram) {
    add(program.number)
    addCounted { add(program.values) }
}

internal fun Recording.addInk(color: Int) {
    add(0f)
    add(color)
}

internal fun Recording.addInk(gradient: Gradient) = add(1f, gradient.number)
