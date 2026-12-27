package dev.huangrass.tile_snapshot

/** Main-thread status only. No images or timers polling a static display. */
internal class LiveFeedback(
    private val afterTimeout: (Runnable) -> Unit,
    private val cancel: (Runnable) -> Unit,
    private val display: (String, Boolean) -> Unit,
    private val remember: (String, String?) -> Unit
) {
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
        this.detail = detail
        if (reason != pending || cause != this.cause) {
            cancel(alarm)
            pending = reason
            this.cause = cause
            afterTimeout(alarm)
        }
        if (first) afterTimeout(stalled)
        // Keep an existing warning readable while a retry is in flight,
        // particularly when the tap to open the controls causes a new frame.
        if (!warning) display(text, false)
    }
}
