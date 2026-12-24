package design.codeux.authpass.passkey_probe

import android.app.Application
import android.os.SystemClock
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

const val TAG = "PasskeyProbe"

/** Holds one Flutter engine without a view, started by the first request. */
class ProbeApplication : Application() {
    /** Stands in for AuthPass's lock. */
    var locked = false

    private val waiting = mutableListOf<() -> Unit>()
    private var ready = false
    private var engine: FlutterEngine? = null
    private lateinit var channel: MethodChannel

    fun call(method: String, args: Map<String, Any>, done: (Result<Any?>) -> Unit) {
        val started = SystemClock.elapsedRealtime()
        start()
        val send = {
            val all = args + ("path" to filesDir.resolve("synthetic.kdbx").path)
            channel.invokeMethod(method, all, object : MethodChannel.Result {
                override fun success(result: Any?) {
                    Log.i(TAG, "$method ${SystemClock.elapsedRealtime() - started} ms")
                    done(Result.success(result))
                }

                override fun error(code: String, message: String?, details: Any?) {
                    // The vault is synthetic. AuthPass must not log this.
                    Log.w(TAG, "$method failed: $message")
                    done(Result.failure(IllegalStateException(method)))
                }

                override fun notImplemented() = done(Result.failure(IllegalStateException(method)))
            })
        }
        if (ready) send() else waiting += send
    }

    private fun start() {
        if (engine != null) return
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(this)
        loader.ensureInitializationComplete(this, null)
        val created = FlutterEngine(this)
        engine = created
        channel = MethodChannel(created.dartExecutor.binaryMessenger, "probe")
        channel.setMethodCallHandler { _, result ->
            ready = true
            result.success(null)
            waiting.forEach { it() }
            waiting.clear()
        }
        created.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "provider")
        )
    }
}
