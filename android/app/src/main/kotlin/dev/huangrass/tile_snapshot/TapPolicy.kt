package dev.huangrass.tile_snapshot

import kotlin.math.roundToInt

internal object TapPolicy {
    private val host = Regex("""\bu\d+ (?:com\.tencent\.mm|com\.ss\.android\.ugc\.aweme|com\.ss\.android\.ugc\.aweme\.lite)/""")
    fun gameWindow(focus: String) = focus.trimStart().startsWith("mCurrentFocus=Window{") &&
        host.containsMatchIn(focus)

    data class Pick(val step: Int, val x: Int, val y: Int)

    // Frame IDs change on redraws, but only a verified move advances the step.
    class Gate {
        private var step: Int? = null
        private var lastAt = 0L

        fun allows(pick: Pick) = step != pick.step
        fun due(now: Long, delay: Int, interval: Int) =
            if (step == null) now + delay else maxOf(now + delay, lastAt + interval)

        fun record(pick: Pick, now: Long) {
            step = pick.step
            lastAt = now
        }
    }

    fun pick(data: Map<*, *>, w: Int, h: Int, screenW: Int, screenH: Int): Pick? {
        val step = data["tapStep"] as? Int ?: return null
        if (step < 0 || data["issue"] != null || data["diagnostic"] != null ||
            data["settling"] == true || data["intro"] == true) return null
        val mark = (data["marks"] as? List<*>)?.firstOrNull() as? List<*> ?: return null
        if (mark.getOrNull(4) != "first") return null
        val x = mark[0] as? Int ?: return null
        val y = mark[1] as? Int ?: return null
        val size = mark[2] as? Int ?: return null
        if (size !in 2..w || x !in size/2..w-size/2 || y !in size/2..h-size/2) return null
        return Pick(step, (x.toDouble() * screenW / w).roundToInt(),
            (y.toDouble() * screenH / h).roundToInt())
    }
}
