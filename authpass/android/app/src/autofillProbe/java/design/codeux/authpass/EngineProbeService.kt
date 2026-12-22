package design.codeux.authpass

import android.app.Application
import android.app.KeyguardManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.service.autofill.*
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

private const val TAG = "AuthPassPing"
private const val LIMIT_MS = 300L

class ProbeApplication : Application(), MainActivity.EngineObserver {
    class Owner(val channel: MethodChannel, val generation: Int) {
        var open = false
    }

    private val launchers = mutableMapOf<FlutterEngine, Owner>()
    private var generation = 0
    val owner get() = launchers.values.singleOrNull()
    var sequence = 0

    override fun onCreate() {
        super.onCreate()
        registerReceiver(object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                launchers.values.forEach { it.open = false }
                Log.i(TAG, "screenOff")
            }
        }, IntentFilter(Intent.ACTION_SCREEN_OFF))
    }

    override fun attach(engine: FlutterEngine, launcher: Boolean) {
        Log.i(TAG, "attach generation=${++generation} launcher=$launcher")
        if (!launcher) return
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "app.authpass/autofill_probe/v1")
        val current = Owner(channel, generation)
        launchers[engine] = current
        channel.setMethodCallHandler { call, result ->
            if (call.method == "ready") {
                current.open = call.arguments == true
                Log.i(TAG, "ready generation=${current.generation} open=${current.open}")
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
    }

    override fun detach(engine: FlutterEngine) {
        val previous = launchers.remove(engine) ?: return
        previous.channel.setMethodCallHandler(null)
        Log.i(TAG, "detach generation=${previous.generation}")
    }
}

/** Replaces the normal provider in the experiment. Never reads a view or returns a dataset. */
class EngineProbeService : AutofillService() {
    private val main = Handler(Looper.getMainLooper())

    override fun onFillRequest(request: FillRequest, signal: CancellationSignal, callback: FillCallback) {
        val start = SystemClock.elapsedRealtimeNanos()
        val client = when (request.fillContexts.lastOrNull()?.structure?.activityComponent?.packageName) {
            "app.a54fixture.one" -> "native"
            "com.android.chrome" -> "chrome"
            else -> return callback.onSuccess(null)
        }
        val app = application as ProbeApplication
        val owner = app.owner
        val seq = ++app.sequence
        val prefix = "seq=$seq client=$client generation=${owner?.generation ?: 0}"
        Log.i(TAG, "$prefix start")
        var done = false
        lateinit var timeout: Runnable
        fun finish(status: String) {
            if (done) return
            done = true
            main.removeCallbacks(timeout)
            signal.setOnCancelListener(null)
            val micros = (SystemClock.elapsedRealtimeNanos() - start) / 1000
            val outcome = when {
                signal.isCanceled -> "cancel"
                micros >= LIMIT_MS * 1000 -> "timeout"
                else -> status
            }
            Log.i(TAG, "$prefix result=$outcome us=$micros")
            if (!signal.isCanceled) callback.onSuccess(null)
        }
        timeout = Runnable { finish("timeout") }
        signal.setOnCancelListener { main.post { finish("cancel") } }
        fun locked() = !getSystemService(PowerManager::class.java).isInteractive ||
            getSystemService(KeyguardManager::class.java).isDeviceLocked
        if (signal.isCanceled) return finish("cancel")
        if (owner == null) return finish("absent")
        if (!owner.open || locked()) return finish("closed")
        main.postDelayed(timeout, LIMIT_MS)
        owner.channel.invokeMethod("ping", seq, object : MethodChannel.Result {
            override fun success(result: Any?) {
                val reply = result as? List<*>
                finish(when {
                    app.owner !== owner || !owner.open || locked() -> "revoked"
                    reply?.size != 3 || reply[0] != seq || reply[2] != true -> "invalid"
                    reply[1] == "paused" -> "paused"
                    else -> "otherLifecycle"
                })
            }
            override fun error(code: String, message: String?, details: Any?) = finish("error")
            override fun notImplemented() = finish("missing")
        })
    }

    override fun onSaveRequest(request: SaveRequest, callback: SaveCallback) = callback.onSuccess()
}
