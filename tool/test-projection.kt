// Compile with ProjectionCheck.kt and run on the JVM.
package dev.huangrass.tile_snapshot

fun main() {
    val width = 900
    val height = 2000
    val samples = IntArray(100 * 223)
    fun control(x: Int, y: Int) = x in 765..885 && y in 400..520
    for (background in listOf(0, 0xffffff, 0x282828)) {
        samples.fill(background)
        var i = 0
        for (y in 100 until 1920 step 9) for (x in 0 until 900 step 9) {
            if (control(x, y)) samples[i] = 0x45560c
            if (y < 200 || y >= 1840) samples[i] = 0x875e2d
            i++
        }
        check(!ProjectionCheck.blank(samples, width, height) { _, _ -> false })
        check(ProjectionCheck.blank(samples, width, height, ::control))
        samples.fill(0x83f1c1, 5500, 6500)
        check(!ProjectionCheck.blank(samples, width, height, ::control))
    }
    samples.fill(0x257823)
    check(!ProjectionCheck.blank(samples, width, height, ::control))
}
