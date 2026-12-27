package dev.huangrass.tile_snapshot

/** Use the existing motion grid. System bars and our own controls can be
 * the only nonblank pixels on an otherwise protected display. */
internal object ProjectionCheck {
    inline fun blank(samples: IntArray, width: Int, height: Int,
                     covered: (Int, Int) -> Boolean): Boolean {
        val step = maxOf(4, width / 100)
        var index = 0
        var count = 0
        var light = 0
        var dark = 0
        var gray = 0
        var level = -1
        for (y in height / 20 until height * 96 / 100 step step) {
            for (x in 0 until width step step) {
                val p = samples[index++]
                if (y < height / 5 || y >= height * 84 / 100 || covered(x, y)) continue
                val r = p and 255
                val g = (p ushr 8) and 255
                val b = (p ushr 16) and 255
                val hi = maxOf(r, g, b)
                val lo = minOf(r, g, b)
                count++
                if (hi <= 22) dark++
                if (lo >= 233) light++
                if (hi - lo <= 5 && hi <= 80) {
                    if (level == -1) level = hi
                    if (kotlin.math.abs(hi - level) <= 4) gray++
                }
                // Enough real content to rule out a blank projection.
                if (count - maxOf(light, dark, gray) > 40) return false
            }
        }
        return count >= 500 && maxOf(light, dark, gray) >= count - count / 200
    }
}
