package design.codeux.authpass

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.view.View
import android.view.WindowManager
import design.codeux.authpass.AppPermissions.State
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference
import java.util.UUID

/** [old] if it continues an old row. Then every login needs a question, also
 * another one than the tapped [login]. */
internal class UnlockOffer(
    val id: Int, val plan: PopupPlan, var expires: Long, val login: String?, val old: Boolean,
    val next: NextLogin? = null,
) {
    val token = "authpass-unlock:" + UUID.randomUUID()
    var started = false
}

/** What Dart needs to choose a login for [offer]. */
internal fun PopupApplication.unlockArguments(offer: UnlockOffer): Map<String, Any?> {
    val next = offer.next?.takeIf { split.valid(offer.plan, it) }
    return offer.plan.arguments(offer.id) +
        mapOf("popupPicker" to true, "old" to (offer.old || next?.linked == false),
            "login" to (next?.login ?: offer.login), "loginKey" to loginKey,
            "account" to next?.account) + permissions.arguments(offer.plan)
}

/** Returns the login which was chosen after an unlock to the app. [values] also
 * says whether it is `allowed`, so that there was no question, or whether to
 * `always` allow it from now on. */
internal fun Activity.fillAfterUnlock(app: PopupApplication, offer: UnlockOffer, values: Map<*, *>?): Boolean {
    val data = fillResult(offer.plan, unlockRow(), values) ?: return false
    if (!app.canUnlock(offer)) return false
    // Expiring while the picker is open must not block a fresh manual choice.
    if (values?.get("continuation") == true &&
        (offer.next?.linked != true || !app.split.valid(offer.plan, offer.next))) return false
    val allowed = values?.get("allowed") as? String
    // The app can have been replaced since the window opened.
    if (allowed != null && (offer.old || app.permissions.check(offer.plan, allowed) != State.ALLOWED)) return false
    setResult(Activity.RESULT_OK, data)
    app.split.filled(offer.plan, values)
    (values?.get("always") as? String)?.let { app.permissions.allow(offer.plan, it) }
    return true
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

/** Keep Chrome's authentication dialog alive while the vault is unlocked. */
class HttpAuthUnlockActivity : PopupUnlockActivity()

/** A new engine only after a validated tap. Never attach a second view to it. */
open class PopupUnlockActivity : MainActivity(), EngineKeeper {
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
                "getRequest" -> result.success(app.unlockArguments(request))
                "fill" -> {
                    if (!hasWindowFocus() ||
                        !fillAfterUnlock(app, request, call.arguments as? Map<*, *>)) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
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
