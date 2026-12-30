package io.jeph.apollo.control

/** Shows the target of an action before it is done. */
internal class Announcement(private val marks: ControlMarks) {
    private var mark: Mark? = null

    /**
     * Returns false if the user hasn't seen this one yet. The screen goes on while they look, so
     * the target then has to be found once more.
     */
    fun covers(mark: Mark?): Boolean {
        if (mark == null) {
            if (this.mark != null) marks.finish(isDone = false)
            forget()
            return true
        }
        val isSame = this.mark?.isSameTargetAs(mark) == true
        this.mark = mark
        if (isSame) marks.correct(mark) else marks.announce(mark)
        return isSame
    }

    fun forget() {
        mark = null
    }
}
