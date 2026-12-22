package design.codeux.authpass

import android.app.Activity
import android.app.Application
import android.app.KeyguardManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import android.widget.Toast
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference
import java.util.UUID
import java.util.WeakHashMap

internal const val TAG = "AuthPassPopup"
private const val WINDOW_MS = 60_000L

internal class Menu(val id: Int, val plan: PopupPlan, val data: Map<*, *>, val labels: List<String>) {
    val rows = labels.map { "AuthPass · $it" } + (data["search"] as String)
    val tokens = rows.map { "authpass-popup:" + UUID.randomUUID() }
    var revision = 0
    var selecting = false
    var consumed = false
}

// All access is on the main looper. The AutofillService can be unbound between
// offering a row and redeeming it, so it must not own the active menu.
class PopupApplication : Application(), MainActivity.EngineObserver {
    internal val handler = Handler(Looper.getMainLooper())
    private var owner = WeakReference<FlutterEngine>(null)
    private val launchers = WeakHashMap<FlutterEngine, Boolean>()
    private var channel: MethodChannel? = null
    private var foreground = false
    private var open = false
    private var deadline = 0L
    private var sequence = 0
    internal var menu: Menu? = null
        private set
    internal var selection = WeakReference<Activity>(null)
    internal var unlock: UnlockOffer? = null
        private set
    private val expire = Runnable { invalidate() }

    override fun onCreate() {
        super.onCreate()
        registerReceiver(object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                revoke()
            }
        }, IntentFilter(Intent.ACTION_SCREEN_OFF))
    }

    override fun attach(engine: FlutterEngine, launcher: Boolean) {
        Log.i(TAG, if (launcher) "launcher" else "picker")
        if (!launcher) return
        launchers[engine] = true
        if (launchers.size != 1) {
            revoke()
            return
        }
        owner = WeakReference(engine)
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "app.authpass/popup/v1").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "open" -> {
                        if (call.arguments != true) revoke()
                        else if (foreground && unlocked() && launchers.size == 1) {
                            open = true
                            deadline = Long.MAX_VALUE
                        }
                    }
                    "invalidate" -> invalidate()
                    else -> return@setMethodCallHandler result.notImplemented()
                }
                result.success(null)
            }
        }
    }

    override fun foreground(engine: FlutterEngine?, visible: Boolean) {
        if (engine == null || engine !== owner.get()) return
        foreground = visible
        if (!open) return
        if (!available()) return revoke()
        deadline = if (visible) Long.MAX_VALUE else SystemClock.elapsedRealtime() + WINDOW_MS
    }

    override fun detach(engine: FlutterEngine) {
        launchers.remove(engine)
        if (owner.get() !== engine) return
        revoke()
        channel?.setMethodCallHandler(null)
        channel = null
        owner.clear()
        foreground = false
    }

    private fun unlocked(): Boolean {
        val keyguard = getSystemService(KeyguardManager::class.java)
        // A work profile can be locked even while the screen is unlocked.
        return getSystemService(PowerManager::class.java).isInteractive &&
            !keyguard.isKeyguardLocked && !keyguard.isDeviceLocked
    }

    private fun available() = open && launchers.size == 1 && owner.get() != null &&
        SystemClock.elapsedRealtime() < deadline && unlocked()

    private fun revoke() {
        open = false
        invalidate()
    }

    internal fun invalidate() {
        menu?.let { channel?.invokeMethod("cancel", mapOf("id" to it.id)) }
        sequence++
        menu = null
        unlock = null
        handler.removeCallbacks(expire)
        selection.get()?.finish()
        selection.clear()
    }

    internal fun endSelection() {
        selection.clear()
        val active = menu ?: return
        active.selecting = false
        // Keep the original menu available for retry, never the private results.
        if (!active.consumed && active.revision > 0) {
            channel?.invokeMethod("cancel", mapOf("id" to active.id, "revision" to active.revision))
        }
    }

    internal fun valid(id: Int) = sequence == id && available()

    internal fun begin(): Int {
        invalidate()
        if (available()) {
            handler.postDelayed(expire, minOf(WINDOW_MS, deadline - SystemClock.elapsedRealtime()))
        }
        return sequence
    }

    internal fun offerUnlock(id: Int, plan: PopupPlan): UnlockOffer? {
        if (sequence != id || !unlocked() || menu != null) return null
        // A timed-out lookup can still reply. Discard its Dart handles.
        channel?.invokeMethod("cancel", mapOf("id" to id))
        handler.removeCallbacks(expire)
        handler.postDelayed(expire, WINDOW_MS)
        return UnlockOffer(id, plan, SystemClock.elapsedRealtime() + WINDOW_MS).also { unlock = it }
    }

    internal fun canUnlock(offer: UnlockOffer) = unlock === offer && unlocked() &&
        SystemClock.elapsedRealtime() < offer.expires

    internal fun startUnlock(offer: UnlockOffer) {
        offer.started = true
        // Allow time to enter the master password without extending reuse.
        offer.expires = SystemClock.elapsedRealtime() + 2 * WINDOW_MS
        handler.removeCallbacks(expire)
        handler.postDelayed(expire, 2 * WINDOW_MS)
    }

    internal fun publish(value: Menu) {
        check(valid(value.id))
        menu = value
    }

    // Saving invalidates the menu. Only the success bit can return after
    // invalidation, never credentials or the private search results.
    internal fun remember(active: Menu) {
        val failure = active.data["rememberFailed"] as String
        fun failed() = Toast.makeText(this, failure, Toast.LENGTH_LONG).show()
        val messenger = channel
        if (messenger == null || !valid(active.id) || !active.consumed ||
            active !== menu || active.plan.site != null) return failed()
        messenger.invokeMethod("remember", mapOf("id" to active.id), object : MethodChannel.Result {
            override fun success(result: Any?) {
                if (result != true) failed()
            }
            override fun error(code: String, message: String?, details: Any?) = failed()
            override fun notImplemented() = failed()
        })
    }

    internal fun call(id: Int, method: String, args: Map<String, Any?>, reply: (Map<*, *>?) -> Unit) {
        val messenger = channel
        if (messenger == null || !valid(id)) return reply(null)
        messenger.invokeMethod(method, args, object : MethodChannel.Result {
            override fun success(result: Any?) = reply(if (valid(id)) result as? Map<*, *> else null)
            override fun error(code: String, message: String?, details: Any?) = reply(null)
            override fun notImplemented() = reply(null)
        })
    }
}
