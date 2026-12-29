package dev.huangrass.tile_snapshot

import java.nio.ByteBuffer
import kotlin.math.abs
import kotlin.math.roundToInt

internal object TapPolicy {
    data class Pick(val step: Int, val x: Int, val y: Int,
                    val frameX: Int, val frameY: Int, val size: Int, val numbered: Boolean = false)

    // Sample the upper half of the selected face, inside the animated gold
    // border and above the label. Compare to the original, never a rolling frame.
    class Target(val pick: Pick, pixels: ByteBuffer, stride: Int) {
        // The number covers the upper centre. For numbered picks use two
        // strips between its 0.25 tile radius and the inner edge of the frame.
        private val columns = if (pick.numbered) intArrayOf(-33, -28, 28, 33) else null
        private val xs = IntArray(if (columns == null) 15 else 16) {
            pick.frameX + if (columns == null) (it % 5 - 2) * pick.size / 8
                else (columns[it % 4] * pick.size / 100f).roundToInt()
        }
        private val ys = IntArray(xs.size) {
            pick.frameY - if (columns == null) (it / 5) * pick.size / 8 else (it / 4) * pick.size / 10
        }
        private val original = IntArray(xs.size) { pixels.getInt(ys[it] * stride + xs[it] * 4) }
        private var confirmedAt: Long? = null

        fun observe(pixels: ByteBuffer, stride: Int, now: Long) {
            var changed = 0
            for (i in original.indices) {
                val a = original[i]
                val b = pixels.getInt(ys[i] * stride + xs[i] * 4)
                if (abs((a and 255) - (b and 255)) > 32 ||
                    abs((a ushr 8 and 255) - (b ushr 8 and 255)) > 32 ||
                    abs((a ushr 16 and 255) - (b ushr 16 and 255)) > 32) changed++
            }
            confirmedAt = if (changed <= 2) now else null
        }

        fun confirmed(now: Long) = confirmedAt?.let { now - it in 0L..400L } == true
    }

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
        val marks = data["marks"] as? List<*> ?: return null
        val mark = marks.firstOrNull() as? List<*> ?: return null
        val count = data["stepCount"] as? Int ?: 0
        if (count != 0 && count !in 2..minOf(6, marks.size)) return null
        if (mark.getOrNull(4) != "first") return null
        val x = mark[0] as? Int ?: return null
        val y = mark[1] as? Int ?: return null
        val size = mark[2] as? Int ?: return null
        if (size !in 2..w || x !in size/2..w-size/2 || y !in size/2..h-size/2) return null
        return Pick(step, (x.toDouble() * screenW / w).roundToInt(),
            (y.toDouble() * screenH / h).roundToInt(), x, y, size, count > 0)
    }
}
