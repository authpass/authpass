package design.codeux.authpass

import android.app.Activity
import android.app.Dialog
import android.os.Bundle
import android.os.Handler
import android.os.SystemClock
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.Window
import io.flutter.embedding.engine.FlutterEngine

/** Locks a window that nobody uses any more, after the time from the settings. The
 * app itself has a [LauncherLock]. */
internal class IdleLock(
    private val handler: Handler,
    private val policy: () -> LockPolicy,
    private val lock: () -> Unit,
) {
    private var running = false
    private var lastInput = 0L
    private val expiry = Runnable { check() }
    var visible = true
        set(value) {
            field = value
            check()
        }

    /** From now on there is something to lock. */
    fun start() {
        running = true
        lastInput = SystemClock.elapsedRealtime()
        check()
    }

    fun input() {
        // The timer can be late, because it stands still while the phone sleeps.
        if (!check()) return
        lastInput = SystemClock.elapsedRealtime()
        check()
    }

    /** False if the time was over. */
    fun check(): Boolean {
        handler.removeCallbacks(expiry)
        if (!running) return true
        val deadline = policy().idleDeadline(lastInput, visible)
        if (deadline == Long.MAX_VALUE) return true
        val remaining = deadline - SystemClock.elapsedRealtime()
        if (remaining > 0) return handler.postDelayed(expiry, remaining)
        lock()
        return false
    }

    fun stop() {
        running = false
        handler.removeCallbacks(expiry)
    }
}

/**
 * Unlocks a vault for one [PendingSave], on top of its [SaveActivity], and holds it
 * until the login is saved. What there is to decide is asked on top of this window,
 * because a vault is open only as long as its window.
 *
 * It closes when it locks. Then the [SaveActivity] appears again, which still has the
 * login, and can open another one.
 */
open class SaveUnlockActivity : VaultUnlockActivity() {
    override val session = "login"
    private var save: PendingSave? = null
    private var panel: SavePanel? = null
    private var dialog: Dialog? = null
    private var another: ((String?) -> Unit)? = null
    private val idle by lazy { IdleLock(app.handler, { app.lockPolicy }, ::lock) }
    private var locksLater = false
    val resumed get() = panel?.resumed == true

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (isFinishing) return
        val save = app.saves.find(intent.data?.schemeSpecificPart)
        // AuthPass can have opened the vault meanwhile, or the window opened twice.
        if (save == null || !save.attach(this)) return finish()
        this.save = save
        panel = SavePanel(this, save, unlock = {}, close = ::close)
    }

    override fun answer(engine: FlutterEngine, missing: (String?) -> Unit) {
        another = missing
        idle.start()
        save?.opened(this, engine.popupChannel())
    }

    /** Shows the list of vaults again. The open ones stay open. */
    internal fun openAnother() {
        val list = another
        // The next question can follow at once.
        another = null
        list?.invoke("")
    }

    internal fun show() {
        val panel = panel ?: return
        if (isFinishing || isDestroyed) return
        if (save?.isUnlocked != true) {
            dialog?.dismiss()
            return
        }
        val dialog = dialog ?: SaveDialog(this, panel::requestClose).also { dialog = it }
        dialog.setContentView(panel.view())
        dialog.show()
        panel.report()
    }

    private fun close() {
        if (save?.close() == true) panel?.forgetLost()
    }

    /** Never in the middle of a write, because that would stop its engine. */
    internal fun lock() {
        if (saving) locksLater = true else finish()
    }

    override fun endSaving() {
        super.endSaving()
        if (locksLater) finish()
    }

    override fun onUserInteraction() {
        super.onUserInteraction()
        panel?.report()
        idle.input()
    }

    override fun onStart() {
        super.onStart()
        idle.visible = true
    }

    override fun onResume() {
        super.onResume()
        panel?.resumed = true
    }

    override fun onPause() {
        panel?.resumed = false
        super.onPause()
    }

    override fun onStop() {
        idle.visible = false
        super.onStop()
    }

    /** The window below appears before this one is destroyed. By then it must know
     * that the vault is closed. */
    override fun finish() {
        end()
        super.finish()
    }

    override fun onDestroy() {
        end()
        super.onDestroy()
    }

    private fun end() {
        idle.stop()
        dialog?.dismiss()
        save?.detach(this)
    }
}

/** On top of the window that has the vault open. */
private class SaveDialog(private val activity: Activity, private val close: () -> Unit) :
    Dialog(activity, R.style.PopupDialog) {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window?.holdSavePanel()
        setCanceledOnTouchOutside(false)
    }

    init {
        requestWindowFeature(Window.FEATURE_NO_TITLE)
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() = close()

    // Android tells only the window of the activity itself about its user.
    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        activity.onUserInteraction()
        return super.dispatchTouchEvent(event)
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        activity.onUserInteraction()
        return super.dispatchKeyEvent(event)
    }
}
