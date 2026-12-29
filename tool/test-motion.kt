// Compile together with BoardMotion.kt and run on the JVM. No device required.
package dev.huangrass.tile_snapshot

import java.nio.ByteBuffer
import java.nio.ByteOrder

fun main() {
    val stride = 720 * 4 + 32
    val buffer = ByteBuffer.allocate(stride * 1600).order(ByteOrder.LITTLE_ENDIAN)
    val tray = TrayProbe(38, 1321, 644, buffer, stride)
    fun block(x: Int, y: Int, w: Int, h: Int, c: Int) {
        for (j in y until y + h) for (i in x until x + w) buffer.putInt(j * stride + i * 4, c)
    }
    fun changed() = tray.changed(buffer, stride) { _, _ -> false }
    block(30, 1200, 630, 110, 0xffffff)
    block(65, 1319, 80, 1, 0xffcbaa)
    check(!changed()) // walking decoration and a short strip
    block(38, 1319, 644, 1, 0xaa6721)
    check(changed()) // only the long rim changes colour
    block(38, 1319, 644, 1, 0)
    block(360, 1367, 1, 1, 0xffffff)
    check(!changed())
    block(350, 1357, 17, 17, 0x986235)
    check(changed())
    check(!tray.changed(buffer, stride) { x, _ -> x in 340..370 })
    val blocked = TrayProbe(38, 1321, 644, buffer, stride)
    block(350, 1357, 17, 17, 0)
    check(blocked.changed(buffer, stride) { _, _ -> false })

    val board = BoardMotion(900, 2000, 1590).apply {
        tile(225, 550, 90)
        tile(450, 1470, 108) // reserve
        tile(450, 550, 90, marked = true)
        tile(765, 550, 90, marked = true)
    }
    val grass = 0x88aa44
    val white = 0xffffff
    val face = 0xc8fff8 // packed RGBA, low byte first
    fun moves(x: Int, y: Int, color: Int = white, area: BoardMotion? = board,
              ignored: Boolean = false, side: Int = 7, settling: Boolean = true): Boolean {
        val check = MotionCheck(settling, area)
        val first = ((y - 100) / 9) * 100 + x / 9
        for (j in 0 until side) for (i in 0 until side) {
            if (check.changed(first + j * 100 + i, color, grass) { ignored }) return true
        }
        return false
    }

    check(!moves(600, 500)) // moving decoration on grass
    check(!moves(600, 1525)) // just above the tray
    check(moves(600, 500, face)) // new tile in an empty place
    check(moves(600, 500, area = null)) // no trustworthy board yet
    check(moves(600, 500, side = 26)) // screen transition
    check(moves(198, 523)) // a tile is picked or covered
    check(!moves(198, 523, ignored = true)) // overlay exclusion
    check(moves(423, 1446))
    check(moves(756, 1603)) // rightmost slot, even when empty
    check(moves(441, 1792)) // tools

    // A pale icon changing size produces only moderate differences.
    val pale = 0xb8da74
    check(!moves(198, 523, pale, side = 6)) // ordinary face keeps the original threshold
    // After a repeat pick, retain the board regions but watch even slight
    // stack motion. The grass between the two stacks can animate indefinitely.
    check(!moves(600, 500, settling = false))
    check(moves(600, 500, face, settling = false))
    check(moves(600, 500, area = null, settling = false))
    check(moves(600, 500, side = 26, settling = false))
    check(moves(198, 523, pale, side = 3, settling = false))
    check(moves(423, 1446, settling = false))
    check(moves(756, 1603, settling = false))
    check(!moves(198, 523, ignored = true, settling = false))
    check(moves(423, 523, pale, side = 6))
    check(!moves(423, 523, pale, ignored = true, side = 6))
    check(!moves(423, 523, pale, side = 2))
    val noise = MotionCheck(true, board)
    for (col in listOf(50, 85)) for (i in -2..2)
        check(!noise.changed(50 * 100 + col + i, pale, grass) { false })

    // The last site is an unnumbered tile. A partial run can leave the
    // remaining badges on screen only if no other tile has changed.
    val sequence = PickMotion(900, 2000, 6).apply {
        for (n in 1..7) add(n * 100, 550, 90, n % 7, label = n <= 3)
    }
    val original = IntArray(100 * 223)
    fun prefix(vararg moved: Int): Int {
        val sample = original.clone()
        for (row in 45..55) for (col in 0..99) {
            val n = (col * 9 + 50) / 100
            val x = col * 9 - n * 100
            val y = row * 9 - 450
            if (n in moved || n in 1..6 && x*x + (y+22)*(y+22) < 20*20 ||
                n in 1..3 && y >= 8) sample[row*100+col] = white
        }
        return sequence.prefix(original, sample)
    }
    check(prefix() == 0)
    check(prefix(1) == 1)
    check(prefix(1, 2, 3, 4, 5) == 5)
    check(prefix(1, 2, 3, 4, 5, 6) == 0)
    check(prefix(2) == 0 && prefix(1, 3) == 0 && prefix(1, 7) == 0)
    check(sequence.prefix(original, IntArray(1)) == 0)

    // Promotion changes both the badge area and the ring. Sample typical
    // phone sizes and offsets with the "all scores" labels covering the base.
    for (w in listOf(720, 900, 1080, 1440)) {
        val step = w/100
        val cols = (w + step - 1) / step
        val d = w/10
        for (shift in 0 until step) {
            val run = PickMotion(w, w*2, 6)
            val y = w/2 + shift
            for (n in 1..7) run.add(d*n + shift, y, d, n % 7, true)
            val clean = IntArray(cols*cols)
            for (taken in 0..6) {
                val image = clean.clone()
                for (row in 0 until cols) for (col in 0 until cols) {
                    val n = (col*step - shift + d/2) / d
                    if (n !in 1..7) continue
                    val dx = (col*step - d*n - shift).toFloat()/d
                    val dy = (w/10 + row*step - y).toFloat()/d
                    val large = n in taken+1..taken+2
                    val cy = dy + if (large) .205f else .245f
                    val radius = if (large) .223f else .177f
                    if (n <= taken || n <= 6 && dx*dx + cy*cy <= radius*radius ||
                        large && maxOf(kotlin.math.abs(dx),kotlin.math.abs(dy)) >= .41f ||
                        taken == 0 && dy >= .085f) image[row*cols+col] = white
                }
                check(run.prefix(clean,image) == taken % 6) { "width $w offset $shift taken $taken" }
            }
        }
    }
}
