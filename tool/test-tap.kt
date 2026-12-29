// Compile with TapPolicy.kt and BoardMotion.kt and run on the JVM.
package dev.huangrass.tile_snapshot

fun main() {
    val data = mapOf("tapStep" to 12, "marks" to listOf(listOf(450, 700, 80, "首选", "first")))
    fun pick(extra: Map<String, Any>) = TapPolicy.pick(data + extra, 900, 2000, 1080, 2400)
    check(pick(emptyMap()) == TapPolicy.Pick(12, 540, 840, 450, 700, 80))
    val gate = TapPolicy.Gate()
    val first = requireNotNull(pick(emptyMap()))
    check(gate.allows(first) && gate.due(100, 600, 1200) == 700L)
    gate.record(first, 710)
    check(!gate.allows(first.copy(x = 320)))
    check(gate.allows(first.copy(step = 13)))
    check(gate.due(900, 600, 1200) == 1910L)
    check(gate.due(2000, 600, 1200) == 2600L)
    for (key in listOf("intro", "settling", "issue", "diagnostic")) check(pick(mapOf(key to true)) == null)
    for (mark in listOf(listOf(-1, 200, 80, "", "first"), listOf(300, 2001, 90, "", "first"),
        listOf(300, 600, 80, "", "tool"), listOf(300, 600, 80, "", "score"), emptyList<Any>())) {
        check(pick(mapOf("marks" to listOf(mark))) == null)
    }
    // Test a padded projection and a differently sized physical display.
    val stride = 928 * 4
    val frame = java.nio.ByteBuffer.allocate(stride * 2000)
    for (x in 430..470) for (y in 680..700)
        frame.putInt(y * stride + x * 4, 0x00aabbcc)
    val target = TapPolicy.Target(first, frame, stride)
    check(!target.confirmed(1000))
    frame.putInt(722 * stride + 450 * 4, 0x00ffffff) // label only
    target.observe(frame, stride, 1100)
    check(target.confirmed(1100) && target.confirmed(1500))
    check(!target.confirmed(1501))
    val replacement = java.nio.ByteBuffer.allocate(900 * 4 * 2000)
    target.observe(replacement, 900 * 4, 1600)
    check(!target.confirmed(1600))
    target.observe(frame, stride, 1700)
    check(target.confirmed(1700))
    for (x in 430..470) frame.putInt(690 * stride + x * 4, 0)
    target.observe(frame, stride, 1710)
    check(!target.confirmed(1710))
    val group = listOf(listOf(450, 700, 80, "", "first"), listOf(600, 700, 80, "", "score"))
    val numbered = requireNotNull(pick(mapOf("marks" to group, "stepCount" to 2)))
    check(numbered == first.copy(numbered = true))
    check(!gate.allows(numbered))
    check(pick(mapOf("marks" to group, "stepCount" to 3)) == null)
    val withBadge = TapPolicy.Target(numbered, frame, stride)
    for (dx in -40..40) for (dy in -40..40) {
        if (PickMotion.badge(dx.toFloat(), dy.toFloat(), 80f) || dy > 4)
            frame.putInt((700 + dy) * stride + (450 + dx) * 4, 0x00ffffff)
    }
    withBadge.observe(frame, stride, 1800)
    check(withBadge.confirmed(1800))
    for (x in 420..428) for (y in 676..700)
        frame.putInt(y * stride + x * 4, 0x00aaaaaa)
    withBadge.observe(frame, stride, 1810)
    check(!withBadge.confirmed(1810))
    println("Tap policy tests passed")
}
