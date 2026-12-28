// Compile together with LiveFeedback.kt and run on the JVM.
package dev.huangrass.tile_snapshot

fun main() {
    var now = 0L
    val pending = linkedMapOf<Runnable, Long>()
    fun advance(ms: Long) {
        now += ms
        while (true) {
            val next = pending.entries.filter { it.value <= now }.minByOrNull { it.value }?.key ?: break
            pending.remove(next)
            next.run()
        }
    }
    val warnings = mutableListOf<Pair<String, String?>>()
    var alert = false
    val feedback = LiveFeedback(
        { now }, { task, delay -> pending[task] = now + delay }, { pending.remove(it) },
        { _, highlighted -> alert = highlighted },
        { message, cause -> warnings.add(message to cause) }
    )

    // A new scan repeatedly invalidates scoring before either can time out.
    repeat(20) {
        feedback.scanStarted()
        feedback.waiting("checking", if (it % 2 == 0) "moving" else "scoring")
        advance(499)
        check(!alert)
        advance(1)
    }
    check(alert && warnings.single().second == null)
    check(feedback.counters()["wait"] == 10000L && feedback.counters()["scans"] == 20)
    check(warnings.single().first !in listOf("moving", "scoring"))
    feedback.holdForMenu()
    check(alert)
    feedback.waiting("checking", "verify", cause = "move")
    advance(9999)
    check(warnings.size == 1)
    advance(1)
    check(warnings.last() == ("verify" to "move"))
    feedback.ready("shown")
    check(!alert && pending.isEmpty())
    check(feedback.counters()["wait"] == 0L && feedback.counters()["scans"] == 0)

    // The specific warning wins if the reason never changed.
    feedback.waiting("checking", "blank", cause = "projection")
    advance(5000)
    feedback.waiting("checking", "blank", cause = "projection")
    advance(4999)
    check(!alert)
    advance(1)
    check(alert && warnings.size == 3 && warnings.last() == ("blank" to "projection"))
    feedback.ready("shown")
    feedback.waiting("checking", "moving")
    advance(9400)
    feedback.waiting("checking", "scoring")
    advance(500)
    feedback.ready("shown")
    advance(11000)
    check(!alert && warnings.size == 3 && pending.isEmpty())

    val frame = LiveFrameTimer(7, 100L)
    frame.enter("settle", 142)
    frame.enter("flutter", 307)
    val expired = frame.snapshot(10142)
    check(expired["scan"] == 42L && expired["settle"] == 165L)
    check(expired["phase"] == "flutter" && expired["flutter"] == 9835L)
    frame.enter("draw", 10167)
    frame.enter("done", 10200)
    check(frame.snapshot(10200)["draw"] == 33L)
    check(expired["total"] == 10042L && "draw" !in expired)
}
