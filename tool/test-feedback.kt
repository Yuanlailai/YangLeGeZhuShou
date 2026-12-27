// Compile together with LiveFeedback.kt and run on the JVM.
package dev.huangrass.tile_snapshot

fun main() {
    var now = 0L
    val pending = linkedMapOf<Runnable, Long>()
    fun advance(ms: Long) {
        now += ms
        while (true) {
            val next = pending.entries.firstOrNull { it.value <= now }?.key ?: break
            pending.remove(next)
            next.run()
        }
    }
    val warnings = mutableListOf<Pair<String, String?>>()
    var alert = false
    val feedback = LiveFeedback(
        { pending[it] = now + 3000 }, { pending.remove(it) },
        { _, highlighted -> alert = highlighted },
        { message, cause -> warnings.add(message to cause) }
    )

    // A new scan repeatedly invalidates scoring before either can time out.
    repeat(6) {
        feedback.waiting("checking", if (it % 2 == 0) "moving" else "scoring")
        advance(499)
        check(!alert)
        advance(1)
    }
    check(alert && warnings.single().second == null)
    check(warnings.single().first !in listOf("moving", "scoring"))
    feedback.holdForMenu()
    check(alert)
    feedback.waiting("checking", "verify", cause = "move")
    advance(2999)
    check(warnings.size == 1)
    advance(1)
    check(warnings.last() == ("verify" to "move"))
    feedback.ready("shown")
    check(!alert && pending.isEmpty())

    // The specific warning wins if the reason never changed.
    feedback.waiting("checking", "blank", cause = "projection")
    advance(1500)
    feedback.waiting("checking", "blank", cause = "projection")
    advance(1500)
    check(alert && warnings.size == 3 && warnings.last() == ("blank" to "projection"))
    feedback.ready("shown")
    feedback.waiting("checking", "moving")
    advance(2400)
    feedback.waiting("checking", "scoring")
    advance(500)
    feedback.ready("shown")
    advance(4000)
    check(!alert && warnings.size == 3 && pending.isEmpty())
}
