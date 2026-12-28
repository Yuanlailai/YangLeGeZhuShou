package dev.huangrass.tile_snapshot

/** Main-thread status only. No images or timers polling a static display. */
internal class LiveFeedback(
    private val now: () -> Long,
    private val schedule: (Runnable, Long) -> Unit,
    private val cancel: (Runnable) -> Unit,
    private val display: (String, Boolean) -> Unit,
    private val remember: (String, String?) -> Unit
) {
    companion object {
        const val TIMEOUT_MS = 10_000L
    }

    private var waitingSince: Long? = null
    private var scans = 0
    fun scanStarted() { scans++ }
    fun counters(): Map<String, Any> = mapOf(
        "wait" to (waitingSince?.let { now() - it } ?: 0L),
        "scans" to scans
    )

    private var pending: String? = null
    private var detail: String? = null
    private var cause: String? = null
    private var warning = false
    // A scan can be superseded during scoring on every attempt. Keep one
    // deadline across those transitions, without blaming the last stage.
    private val stalled = Runnable {
        if (pending != null && !warning) {
            warning = true
            val text = "提示更新超时，可暂停后继续识别"
            display(text, true)
            remember(text, null)
        }
    }
    private val alarm = Runnable {
        pending?.let {
            cancel(stalled)
            warning = true
            display(it, true)
            remember(if (detail.isNullOrBlank()) it else "$it。$detail", cause)
        }
    }

    fun ready(text: String) {
        cancel(alarm)
        cancel(stalled)
        pending = null
        waitingSince = null
        scans = 0
        detail = null
        cause = null
        warning = false
        display(text, false)
    }

    fun holdForMenu() {
        if (!warning) ready("收起菜单后继续识别")
    }

    // A specific diagnosis still needs a full quiet interval. It can replace
    // a generic timeout even when a static display emits no further frames.
    fun waiting(text: String, reason: String, detail: String? = null, cause: String? = null) {
        val first = pending == null
        if (first) waitingSince = now()
        this.detail = detail
        if (reason != pending || cause != this.cause) {
            cancel(alarm)
            pending = reason
            this.cause = cause
            schedule(alarm, TIMEOUT_MS)
        }
        if (first) schedule(stalled, TIMEOUT_MS)
        // Keep an existing warning readable while a retry is in flight,
        // particularly when the tap to open the controls causes a new frame.
        if (!warning) display(text, false)
    }
}

// Main-thread milestones for just one projection revision. Report durations,
// never compare an Android uptime timestamp to the Flutter clock.
internal class LiveFrameTimer(val id: Int, val start: Long) {
    private var since = start
    private var phase = "scan"
    private val durations = mutableMapOf<String, Long>()

    fun enter(next: String, now: Long) {
        durations[phase] = now - since
        phase = next
        since = now
    }

    fun snapshot(now: Long): Map<String, Any> =
        durations + mapOf(phase to now - since, "phase" to phase, "total" to now - start)
}
