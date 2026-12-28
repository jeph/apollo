package io.jeph.apollo.timing

internal class FakeClock {
    private class Task(val due: Long, val action: () -> Unit)

    private val tasks = mutableListOf<Task>()
    private var time = 0L

    fun now() = time

    fun schedule(delayMs: Long, action: () -> Unit): () -> Unit {
        val task = Task(time + delayMs, action)
        tasks += task
        return { tasks -= task }
    }

    fun advance(ms: Long) {
        val end = time + ms
        while (true) {
            val next = tasks.filter { it.due <= end }.minByOrNull { it.due } ?: break
            tasks -= next
            time = next.due
            next.action()
        }
        time = end
    }
}
