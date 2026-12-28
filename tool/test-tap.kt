// Compile with TapPolicy.kt and run on the JVM.
package dev.huangrass.tile_snapshot

fun main() {
    val data = mapOf("tapStep" to 12, "marks" to listOf(listOf(450, 700, 80, "首选", "first")))
    fun pick(extra: Map<String, Any>) = TapPolicy.pick(data + extra, 900, 2000, 1080, 2400)
    check(pick(emptyMap()) == TapPolicy.Pick(12, 540, 840))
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
    check(TapPolicy.gameWindow("  mCurrentFocus=Window{abc u0 com.tencent.mm/.AppBrandUI}"))
    check(TapPolicy.gameWindow("mCurrentFocus=Window{abc u10 com.ss.android.ugc.aweme/.Main}"))
    check(!TapPolicy.gameWindow("mCurrentFocus=Window{a u0 com.tencent.mm.other/.Main}"))
    check(!TapPolicy.gameWindow("mCurrentFocus=null"))
    check(!TapPolicy.gameWindow("mCurrentFocus=Window{a u0 com.android.systemui/.Main}"))
    println("Tap policy tests passed")
}
