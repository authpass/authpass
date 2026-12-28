package design.codeux.authpass

import android.content.Intent
import android.os.Bundle
import android.view.View
import android.view.WindowManager
import androidx.annotation.CallSuper
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Unlocks a vault in its own engine for one request by Android, and may also
 * save it. The engine ends with the window, unless [transfer] passes it on.
 *
 * Also for Android 12, so nothing here may need a later version.
 */
abstract class VaultUnlockActivity : MainActivity(), EngineKeeper, VaultSaver {
    internal val app get() = application as PopupApplication
    // Two screens can ask at once, while one replaces the other.
    private val questions = ArrayDeque<MethodChannel.Result>()
    // Vaults opened in this window are current only until someone else saves.
    private var version = 0
    final override var saving = false
        private set
    private var allowBack = {}

    /** The name of an `UnlockRequest` in Dart. */
    protected abstract val session: String

    /** A vault was unlocked. Finish the activity, or call [missing] if there is
     * nothing to offer, with the site or an empty string. */
    protected abstract fun answer(engine: FlutterEngine, missing: (String?) -> Unit)

    override fun createFlutterFragment(): FlutterFragment =
        FlutterFragment.NewEngineFragmentBuilder(PopupUnlockFragment::class.java)
            .initialRoute("/autofill")
            .shouldDelayFirstAndroidViewDraw(true)
            .shouldAutomaticallyHandleOnBackPressed(true)
            .build<PopupUnlockFragment>()

    override fun onCreate(savedInstanceState: Bundle?) {
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        super.onCreate(savedInstanceState)
        setResult(RESULT_CANCELED)
        if (savedInstanceState != null) return finish()
        version = app.vaultVersion
        window.decorView.filterTouchesWhenObscured = true
        window.decorView.importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
        window.decorView.importantForContentCapture = View.IMPORTANT_FOR_CONTENT_CAPTURE_NO_EXCLUDE_DESCENDANTS
    }

    override fun onNewIntent(intent: Intent) = finish()

    @CallSuper
    override fun transfer(engine: FlutterEngine): Boolean {
        // The handler captures this activity, the engine can outlive it.
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler(null)
        return false
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.popupChannel().setMethodCallHandler { call, result ->
            when (call.method) {
                "session" -> result.success(session)
                "open", "invalidate" -> result.success(null)
                // Typing on the screen isn't an interaction for Android.
                "userEdit" -> {
                    onUserInteraction()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method != "unlocked") return@setMethodCallHandler result.notImplemented()
            if (isFinishing || isDestroyed) return@setMethodCallHandler result.success(null)
            questions.add(result)
            if (questions.size == 1) next(flutterEngine)
        }
    }

    private fun next(engine: FlutterEngine): Unit = answer(engine) { site ->
        questions.removeFirst().success(site)
        if (questions.isNotEmpty()) next(engine)
    }

    /** Whether nobody else has saved a vault since this window opened, or may
     * do so now. */
    protected fun onlyWriter() = app.vaultVersion == version && app.vaultWriter(this) === VaultWriter.Window

    /** From now on Back does nothing. Closing the window would stop its engine
     * in the middle of saving. */
    internal fun beginSaving() {
        saving = true
        allowBack = ignoreBack()
    }

    /** Only for a window that stays open afterwards. */
    internal open fun endSaving() {
        saving = false
        allowBack()
    }

    override fun blocksBack() = saving || super.blocksBack()

    override fun onDestroy() {
        app.vaultSaveLost(this)
        super.onDestroy()
    }

    private companion object {
        const val CHANNEL = "app.authpass/passkey"
    }
}
