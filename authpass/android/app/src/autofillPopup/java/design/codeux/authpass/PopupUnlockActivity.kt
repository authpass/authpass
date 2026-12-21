package design.codeux.authpass

import android.content.Intent
import android.os.Bundle
import android.view.View
import android.view.WindowManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference
import java.util.UUID

internal class UnlockOffer(val id: Int, val plan: PopupPlan, var expires: Long) {
    val token = "authpass-unlock:" + UUID.randomUUID()
    var started = false
}

/** A new engine only after a validated tap. It never becomes a warm owner. */
class PopupUnlockActivity : MainActivity() {
    private val app get() = application as PopupApplication
    private var offer: UnlockOffer? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        val request = app.unlock
        if (savedInstanceState == null && request != null && request.started &&
            intent.getIntExtra("request", -1) == request.id && app.canUnlock(request) &&
            app.selection.get() == null) {
            offer = request
            app.selection = WeakReference(this)
        }
        super.onCreate(savedInstanceState)
        setResult(RESULT_CANCELED, Intent().putExtras(Bundle.EMPTY))
        if (offer == null) return finish()
        window.decorView.importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
        window.decorView.importantForContentCapture = View.IMPORTANT_FOR_CONTENT_CAPTURE_NO_EXCLUDE_DESCENDANTS
    }

    override fun onNewIntent(intent: Intent) = finish()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "app.authpass/autofill").setMethodCallHandler { call, result ->
            val request = offer
            if (request == null || !app.canUnlock(request) || app.selection.get() !== this ||
                isFinishing || isDestroyed) return@setMethodCallHandler result.success(null)
            when (call.method) {
                "getRequest" -> result.success(request.plan.arguments(request.id) + ("popupPicker" to true))
                "fill" -> {
                    val data = fillResult(request.plan, getString(R.string.autofill_unlock),
                        call.arguments as? Map<*, *>)
                    if (data == null || !hasWindowFocus() || !app.canUnlock(request)) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    setResult(RESULT_OK, data)
                    result.success(true)
                    app.invalidate()
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        if (app.selection.get() === this) {
            app.selection.clear()
            offer?.started = false
        }
        super.onDestroy()
    }
}
