package dev.huangrass.tile_snapshot

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/** Root is requested only by the explicit button. Never persist an armed switch. */
internal object RootAccess {
    private val main = Handler(Looper.getMainLooper())
    var granted: Boolean? = null
    var enabled = false
    private fun prefs(context: Context) = context.getSharedPreferences("autoTap", 0)
    fun delay(context: Context) = prefs(context).getInt("delay", 600).coerceIn(150, 5000)
    fun interval(context: Context) = prefs(context).getInt("interval", 1200).coerceIn(500, 10000)

    fun configure(context: Context, auto: Boolean, delay: Int, interval: Int) {
        enabled = auto && granted == true
        prefs(context).edit().putInt("delay", delay.coerceIn(150, 5000))
            .putInt("interval", interval.coerceIn(500, 10000)).apply()
    }

    private fun notifications(context: Context) = Build.VERSION.SDK_INT < 33 ||
        context.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED

    fun state(context: Context) = mapOf(
        "root" to granted, "enabled" to enabled,
        "overlay" to Settings.canDrawOverlays(context), "notifications" to notifications(context),
        "delay" to delay(context), "interval" to interval(context)
    )

    // Run on a worker. A slow or dismissed su prompt must not block the UI.
    private fun <T> shell(command: String, timeout: Long, use: (Process) -> T): T {
        val process = ProcessBuilder("su", "-c", command).start()
        val kill = Runnable { process.destroy() }
        main.postDelayed(kill, timeout)
        try {
            return use(process)
        } finally {
            main.removeCallbacks(kill)
            process.destroy()
        }
    }

    fun authorize(context: Context): Boolean = runCatching {
        val pkg = context.packageName
        require(pkg.matches(Regex("[a-zA-Z0-9_.]+")))
        val user = android.os.Process.myUid() / 100000
        val commands = buildList {
            add("[ \"\$(id -u)\" = 0 ] || exit 1")
            if (!Settings.canDrawOverlays(context))
                add("appops set --user $user $pkg SYSTEM_ALERT_WINDOW allow")
            if (!notifications(context))
                add("pm grant --user $user $pkg android.permission.POST_NOTIFICATIONS")
            // Permission failures are reflected independently in state().
            add("id -u")
        }
        shell(commands.joinToString("\n"), 30000) { process ->
            val output = process.inputStream.bufferedReader().readLines()
            process.waitFor() == 0 && output.lastOrNull()?.trim() == "0"
        }
    }.getOrDefault(false)

    enum class Result { SENT, STALE, WRONG_WINDOW, FAILED }

    // Check focus *after* su starts. Wait for a final main-thread frame check
    // before allowing this one command to proceed. No taps queue in the shell.
    fun tap(x: Int, y: Int, current: () -> Boolean): Result = runCatching {
        val command = """
            [ "$(id -u)" = 0 ] || exit 1
            dumpsys window | grep -m 1 'mCurrentFocus=' || echo unknown
            read answer && [ "${'$'}answer" = go ] && /system/bin/input tap $x $y
        """.trimIndent()
        shell(command, 4000) { process ->
            val focus = process.inputStream.bufferedReader().readLine() ?: return@shell Result.FAILED
            if (!TapPolicy.gameWindow(focus)) return@shell Result.WRONG_WINDOW
            val checked = CountDownLatch(1)
            var valid = false
            main.post {
                valid = current()
                checked.countDown()
            }
            if (!checked.await(350, TimeUnit.MILLISECONDS) || !valid) return@shell Result.STALE
            process.outputStream.use { it.write("go\n".toByteArray()) }
            if (process.waitFor() == 0) Result.SENT else Result.FAILED
        }
    }.getOrDefault(Result.FAILED)
}
