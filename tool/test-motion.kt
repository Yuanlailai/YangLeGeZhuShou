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
}
