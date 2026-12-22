package design.codeux.authpass

import android.graphics.Color
import android.os.Handler
import android.os.SystemClock
import android.view.View
import android.view.ViewGroup
import io.flutter.plugin.common.MethodChannel

/** One main window. An open vault can outlive its autofill permission. */
internal class LauncherLock(
    private val activity: MainActivity,
    private val channel: MethodChannel,
    private val handler: Handler,
    private val policy: () -> LockPolicy,
    private val revoke: () -> Unit,
) {
    private var visible = false
    private var active = false
    private var lastInput = 0L
    private var generation = 0
    // Only the next trip to the system key-file picker belongs to this
    // unlock. Screen off and timed expiry always reset the whole attempt.
    var pickingKey = false
    private var authenticating = false
    private var cover: View? = null
    private val expiry = Runnable { checkDeadline() }
    var locked = false
        private set
    val deadline get() = policy().idleDeadline(lastInput, visible)
    val blocksBack get() = locked || cover != null
    val eligible get() = active && !locked && SystemClock.elapsedRealtime() < deadline

    fun files(open: Boolean) {
        if (open == active) return
        active = open
        locked = false
        authenticating = false
        pickingKey = false
        lastInput = SystemClock.elapsedRealtime()
        checkDeadline()
    }

    fun foreground(value: Boolean) {
        visible = value
        if (locked && !visible && policy().idle == 0) {
            if (!pickingKey) lock()
            pickingKey = false
            return
        }
        checkDeadline()
    }

    fun input() {
        if (!visible || !active) return
        val now = SystemClock.elapsedRealtime()
        if ((!locked || authenticating) && now >= deadline) return lock()
        authenticating = locked
        lastInput = now
        checkDeadline()
    }

    fun checkDeadline() {
        handler.removeCallbacks(expiry)
        if (!active || (locked && !authenticating) || deadline == Long.MAX_VALUE) return
        val remaining = deadline - SystemClock.elapsedRealtime()
        if (remaining <= 0) lock() else handler.postDelayed(expiry, remaining)
    }

    fun lock() {
        if (!active) {
            // Screen off while the first vault is still being opened.
            channel.invokeMethod("cancelUnlocks", null)
            return
        }
        locked = true
        authenticating = false
        pickingKey = false
        val token = ++generation
        handler.removeCallbacks(expiry)
        revoke()
        // Flutter can be paused. Keep the previous frame covered until the
        // new locked UI has painted, including the first frame after resume.
        if (cover == null) {
            val root = activity.window.decorView as ViewGroup
            cover = View(activity).apply {
                setBackgroundColor(Color.BLACK)
                isClickable = true
                isFocusableInTouchMode = true
                root.addView(this, -1, -1)
                requestFocus()
            }
        }
        channel.invokeMethod("autoLock", token, object : MethodChannel.Result {
            override fun success(result: Any?) {
                if (result != true) return
                cover?.postOnAnimation {
                    if (generation == token) uncover()
                }
            }
            override fun error(code: String, message: String?, details: Any?) = Unit
            override fun notImplemented() = Unit
        })
    }

    fun resumeDrafts(token: Int?): Boolean {
        checkDeadline()
        if (!visible || !locked || generation != token || !active) return false
        locked = false
        authenticating = false
        pickingKey = false
        lastInput = SystemClock.elapsedRealtime()
        checkDeadline()
        return true
    }

    private fun uncover() {
        val view = cover ?: return
        (view.parent as? ViewGroup)?.removeView(view)
        cover = null
    }

    fun dispose() {
        handler.removeCallbacks(expiry)
        channel.setMethodCallHandler(null)
        uncover()
    }
}
