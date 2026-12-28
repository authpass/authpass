package design.codeux.authpass

import android.graphics.Color
import android.os.Handler
import android.os.SystemClock
import android.view.View
import android.view.ViewGroup
import androidx.activity.OnBackPressedCallback
import io.flutter.plugin.common.MethodChannel

/** One main window. An open vault can outlive its autofill permission. */
internal class LauncherLock(
    private val activity: MainActivity,
    private val channel: MethodChannel,
    private val handler: Handler,
    private val policy: () -> LockPolicy,
    private val revoke: () -> Unit,
) {
    var visible = false
        private set
    private var ready = false
    private var active = false
    private var lastInput = 0L
    private var generation = 0
    // Only the next trip to the system file picker belongs to this
    // unlock. Screen off and timed expiry always reset the whole attempt.
    var pickingFile = false
    private var authenticating = false
    private var cover: View? = null
        set(value) {
            field = value
            updateBack()
        }
    private val expiry = Runnable { checkDeadline() }
    var locked = false
        private set(value) {
            field = value
            updateBack()
        }
    /** Swallows Back while it is registered. */
    private val noBack = object : OnBackPressedCallback(true) {
        override fun handleOnBackPressed() = Unit
    }
    private var backBlocked = false
    val deadline get() = policy().idleDeadline(lastInput, visible)
    val blocksBack get() = locked || cover != null
    /** Even while it is locked. */
    val holdsVault get() = active
    val eligible get() = active && !locked && SystemClock.elapsedRealtime() < deadline

    fun files(open: Boolean) {
        ready = true
        if (open == active) return
        active = open
        locked = false
        authenticating = false
        pickingFile = false
        lastInput = SystemClock.elapsedRealtime()
        checkDeadline()
    }

    /** Of all callbacks the one which was added last gets Back. Flutter adds its
     * own again at every start, so this one then has to be added again too. */
    private fun updateBack(started: Boolean = false) {
        if (backBlocked == blocksBack && !started) return
        backBlocked = blocksBack
        noBack.remove()
        if (backBlocked) activity.onBackPressedDispatcher.addCallback(noBack)
    }

    fun foreground(value: Boolean) {
        visible = value
        if (visible) updateBack(started = true)
        if (!visible && policy().idle == 0) {
            // Only an already locked reauthentication screen can stay as is.
            // Ordinary pickers must still hide and revoke any open vaults.
            val picker = pickingFile
            pickingFile = false
            if (!locked || !picker) lock(forFilePicker = picker)
            return
        }
        checkDeadline()
    }

    fun input() {
        if (!visible || !ready) return
        val now = SystemClock.elapsedRealtime()
        if (tracking && now >= deadline) return lock()
        authenticating = !active || locked
        lastInput = now
        checkDeadline()
    }

    private val tracking get() = (active && !locked) || authenticating

    fun checkDeadline() {
        handler.removeCallbacks(expiry)
        if (!tracking || deadline == Long.MAX_VALUE) return
        val remaining = deadline - SystemClock.elapsedRealtime()
        if (remaining <= 0) lock() else handler.postDelayed(expiry, remaining)
    }

    fun lock(forFilePicker: Boolean = false) {
        if (!ready) return
        // Cover and clear the first password prompt too. There is no vault
        // to resume in that case, so leave Back enabled after the new frame.
        locked = active
        authenticating = false
        pickingFile = false
        val token = ++generation
        handler.removeCallbacks(expiry)
        if (active) revoke()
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
        val method = if (forFilePicker) "lockForFilePicker" else "autoLock"
        channel.invokeMethod(method, token, object : MethodChannel.Result {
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
        pickingFile = false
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
        noBack.remove()
    }
}
