package design.codeux.authpass

import android.content.Intent
import android.os.Bundle
import android.view.View
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference
import java.util.UUID

internal class UnlockOffer(val id: Int, val plan: PopupPlan, var expires: Long, val login: String?) {
    val token = "authpass-unlock:" + UUID.randomUUID()
    var started = false
}

/** An activity whose engine may outlive it. */
internal interface EngineKeeper {
    /** True if the engine has a new owner. */
    fun transfer(engine: FlutterEngine): Boolean
}

/** FlutterFragment, not the activity, owns a newly created engine. Decide
 * whether to transfer ownership only during final fragment teardown. */
class PopupUnlockFragment : FlutterFragment() {
    private var transferred = false

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        super.cleanUpFlutterEngine(flutterEngine)
        transferred = (activity as? EngineKeeper)?.transfer(flutterEngine) == true
    }

    override fun shouldDestroyEngineWithHost() = !transferred
}

/** A new engine only after a validated tap. Never attach a second view to it. */
class PopupUnlockActivity : MainActivity(), EngineKeeper {
    private val app get() = application as PopupApplication
    private var offer: UnlockOffer? = null
    private var completed: PickerGrant? = null

    override fun createFlutterFragment(): FlutterFragment =
        FlutterFragment.NewEngineFragmentBuilder(PopupUnlockFragment::class.java)
            .initialRoute("/autofill")
            .shouldDelayFirstAndroidViewDraw(true)
            .shouldAutomaticallyHandleOnBackPressed(true)
            .build<PopupUnlockFragment>()

    override fun transfer(engine: FlutterEngine): Boolean {
        // The result handler captures this activity. Remove it before the
        // engine can outlive the window, including on an unsuccessful transfer.
        MethodChannel(engine.dartExecutor.binaryMessenger, "app.authpass/autofill")
            .setMethodCallHandler(null)
        val grant = completed ?: return false
        completed = null
        return isFinishing && !isChangingConfigurations && app.retain(engine, grant)
    }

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
        // Another app must not cover the question whether to share a login.
        window.decorView.filterTouchesWhenObscured = true
        window.decorView.importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
        window.decorView.importantForContentCapture = View.IMPORTANT_FOR_CONTENT_CAPTURE_NO_EXCLUDE_DESCENDANTS
    }

    override fun onNewIntent(intent: Intent) = finish()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.popupChannel().setMethodCallHandler { call, result ->
            if (call.method == "session") result.success("picker") else result.notImplemented()
        }
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "app.authpass/autofill").setMethodCallHandler { call, result ->
            val request = offer
            if (request == null || !app.canUnlock(request) || app.selection.get() !== this ||
                isFinishing || isDestroyed) return@setMethodCallHandler result.success(null)
            when (call.method) {
                "getRequest" -> result.success(request.plan.arguments(request.id) + mapOf(
                    "popupPicker" to true, "login" to request.login, "loginKey" to app.loginKey
                ) + app.permissions.arguments(request.plan))
                "fill" -> {
                    val values = call.arguments as? Map<*, *>
                    val data = fillResult(request.plan, unlockRow(), values)
                    if (data == null || !hasWindowFocus() || !app.canUnlock(request) ||
                        !app.permissions.accepts(request.plan, values?.get("allowed") as? String)) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    setResult(RESULT_OK, data)
                    (values?.get("always") as? String)?.let { app.permissions.allow(request.plan, it) }
                    result.success(true)
                    completed = app.finishUnlock(flutterEngine)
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
