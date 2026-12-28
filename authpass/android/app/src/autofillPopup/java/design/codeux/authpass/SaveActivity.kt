package design.codeux.authpass

import android.app.Activity
import android.app.ActivityManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.IntentSender
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.text.Editable
import android.text.InputType
import android.text.TextWatcher
import android.text.format.DateUtils
import android.view.Gravity
import android.view.View
import android.view.Window
import android.view.WindowManager
import android.view.accessibility.AccessibilityManager
import android.view.inputmethod.EditorInfo
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.LinearLayout.LayoutParams
import android.widget.LinearLayout.LayoutParams.MATCH_PARENT
import android.widget.LinearLayout.LayoutParams.WRAP_CONTENT
import android.widget.ProgressBar
import android.widget.ScrollView
import android.window.OnBackInvokedDispatcher

private const val SCHEME = "authpass-save"
private const val SAVED_MS = 5_000

/** Only the token leaves AuthPass. The app with the form starts the window. */
internal fun Context.saveWindow(token: String): IntentSender = PendingIntent.getActivity(
    this, 0, saveIntent(token), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_ONE_SHOT,
).intentSender

/** Every window gets a task of its own. In the task of a browser, a tap on the
 * browser's icon would close it. In a common one, the first window would take the
 * others along when it closes. */
private fun Context.saveIntent(token: String) = Intent(this, SaveActivity::class.java)
    .setAction(Intent.ACTION_VIEW).setData(Uri.fromParts(SCHEME, token, null))
    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_MULTIPLE_TASK)

/** On top of AuthPass, which somebody just opened. Android can have removed the window
 * and kept its task, or never have opened it. */
internal fun Context.bringSaveWindow(token: String) {
    val task = getSystemService(ActivityManager::class.java).appTasks
        .firstOrNull { it.taskInfo?.baseIntent?.data == saveIntent(token).data }
    if (task != null) task.moveToFront() else startActivity(saveIntent(token))
}

/** English if Dart sent no [texts], because AuthPass isn't open. */
internal fun Context.saveText(texts: Map<*, *>, key: String): String =
    texts[key] as? String ?: getString(saveTexts.getValue(key))

private val saveTexts = mapOf(
    "title" to R.string.save_title,
    "saving" to R.string.save_saving,
    "saved" to R.string.save_saved,
    "no_username" to R.string.save_no_username,
    "username" to R.string.save_username,
    "store" to R.string.save_store,
    "without" to R.string.save_without,
    "vault" to R.string.save_vault,
    "failed" to R.string.save_failed,
    "retry" to R.string.save_retry,
    "other_vault" to R.string.save_other_vault,
    "copy" to R.string.save_copy,
    "discard" to R.string.save_discard,
    "unreadable" to R.string.save_unreadable,
    "different" to R.string.save_different,
    "closed" to R.string.save_closed,
    "error" to R.string.save_error,
    "lost" to R.string.save_lost,
    "late" to R.string.save_late,
    "website" to R.string.save_website,
    "app" to R.string.save_app,
    "close" to R.string.save_close,
    "cancel" to R.string.save_cancel,
)

/** Shows one [PendingSave] on top of the app with the form. */
class SaveActivity : Activity() {
    private val app get() = application as PopupApplication
    private var save: PendingSave? = null
    private var lost = emptyList<LostLogin>()
    var resumed = false
        private set
    private val closeSaved = Runnable { close() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        requestWindowFeature(Window.FEATURE_NO_TITLE)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        if (Build.VERSION.SDK_INT < 31) return finishAndRemoveTask()
        val width = resources.configuration.screenWidthDp
        window.setLayout(dp(minOf(328, width - 32)), WindowManager.LayoutParams.WRAP_CONTENT)
        window.setBackgroundDrawable(rounded(R.color.popup_background, 20))
        window.setDimAmount(0.44f)
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        window.decorView.importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
        window.decorView.importantForContentCapture = View.IMPORTANT_FOR_CONTENT_CAPTURE_NO_EXCLUDE_DESCENDANTS
        // A tap next to the window must not lose the login.
        setFinishOnTouchOutside(false)
        if (Build.VERSION.SDK_INT >= 33) {
            onBackInvokedDispatcher.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT) { close() }
        }
        save = app.saves.find(intent.data?.schemeSpecificPart)
        lost = app.saves.lost()
        // It was reported meanwhile, for example in the app.
        if (save == null && lost.isEmpty()) return finishAndRemoveTask()
        save?.attach(this)
        show()
    }

    // Android 12 has no callbacks for Back.
    @Deprecated("Deprecated in Java")
    override fun onBackPressed() = close()

    private fun close() {
        if (save?.close() == false) return
        app.saves.forget(lost.map { it.id })
        finishAndRemoveTask()
    }

    private fun text(key: String) = saveText(save?.texts ?: emptyMap<Any, Any>(), key)

    fun show() {
        val step = save?.step
        val padding = dp(18)
        setContentView(ScrollView(this).apply {
            addView(LinearLayout(context).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(padding, dp(10), padding, padding)
                val failed = step is SaveStep.Failed || step == null && lost.any { !it.saved }
                val title = if (failed) "failed" else "title"
                // Nobody can take back what is being written.
                val stop = if (save?.writing == true) null else text(if (step is SaveStep.Done) "close" else "cancel")
                heading(text(title), stop) { close() }
                save?.let { target(it) }
                when (step) {
                    SaveStep.Working -> working()
                    SaveStep.AskUsername -> askUsername()
                    is SaveStep.AskVault -> askVault(step.vaults)
                    is SaveStep.Done -> message(step.message)
                    is SaveStep.Failed -> failed(step)
                    null -> Unit
                }
                lost.forEach { login ->
                    val time = DateUtils.formatDateTime(context, login.time,
                        DateUtils.FORMAT_SHOW_DATE or DateUtils.FORMAT_SHOW_TIME or DateUtils.FORMAT_ABBREV_ALL)
                    message(text(if (login.saved) "late" else "lost").replace("{time}", time))
                }
                if (step == null || step is SaveStep.Done) buttons { main(text("close")) { close() } }
            })
        })
        report()
    }

    /** Something counts as reported only if somebody can see it. */
    private fun report() {
        app.handler.removeCallbacks(closeSaved)
        if (!resumed) return
        save?.shown()
        val step = save?.step
        if (step !is SaveStep.Done) return
        // Other logins that were lost need more time.
        if (!step.saved || lost.isNotEmpty()) return
        val delay = getSystemService(AccessibilityManager::class.java).getRecommendedTimeoutMillis(
            SAVED_MS, AccessibilityManager.FLAG_CONTENT_TEXT or AccessibilityManager.FLAG_CONTENT_CONTROLS)
        app.handler.postDelayed(closeSaved, delay.toLong())
    }

    override fun onResume() {
        super.onResume()
        resumed = true
        report()
    }

    override fun onPause() {
        resumed = false
        app.handler.removeCallbacks(closeSaved)
        super.onPause()
    }

    override fun onDestroy() {
        app.handler.removeCallbacks(closeSaved)
        save?.detach(this, finishing = isFinishing)
        super.onDestroy()
    }

    private fun LinearLayout.target(save: PendingSave) {
        val requester = save.requester ?: return
        if (save.site != null) {
            detail(R.drawable.popup_web, text("website"), save.site)
        } else {
            detail(R.drawable.popup_app, text("app"), requester, app.permissions.name(requester))
        }
    }

    private fun LinearLayout.message(value: String) = addView(caption(value, 15f).apply {
        setPadding(0, dp(8), 0, dp(8))
        accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
    })

    private fun LinearLayout.working() = addView(LinearLayout(context).apply {
        gravity = Gravity.CENTER_VERTICAL
        setPadding(0, dp(12), 0, dp(12))
        addView(ProgressBar(context), LayoutParams(dp(24), dp(24)).apply { marginEnd = dp(12) })
        addView(caption(text("saving"), 15f))
    })

    private fun LinearLayout.askUsername() {
        message(text("no_username"))
        val input = EditText(context).apply {
            setText(save?.draft)
            hint = text("username")
            textSize = 16f
            isSingleLine = true
            // It must not get into the state that Android stores.
            isSaveEnabled = false
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS or
                InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS
            imeOptions = EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING or
                EditorInfo.IME_FLAG_NO_EXTRACT_UI or EditorInfo.IME_ACTION_DONE
        }
        addView(input, LayoutParams(MATCH_PARENT, WRAP_CONTENT))
        buttons {
            plain(text("without")) { save?.answerUsername(null) }
            val store = main(text("store")) { save?.answerUsername(input.text.toString()) }
            store.isEnabled = input.text.isNotBlank()
            input.addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence, start: Int, count: Int, after: Int) = Unit
                override fun onTextChanged(s: CharSequence, start: Int, before: Int, count: Int) = Unit
                override fun afterTextChanged(s: Editable) {
                    save?.draft = s.toString()
                    store.isEnabled = s.isNotBlank()
                }
            })
        }
    }

    private fun LinearLayout.askVault(vaults: List<PasskeyVault>) {
        addView(caption(text("vault"), 13f, R.color.popup_secondary).apply { setPadding(0, dp(8), 0, 0) })
        vaults.forEach { vault -> plain(vault.name) { save?.answerVault(vault) } }
    }

    private fun LinearLayout.failed(step: SaveStep.Failed) {
        message(step.message)
        val password = save?.login?.password
        if (password != null) plain(text("copy")) { SecretClipboard.copy(context, password) }
        if (step.otherVault) plain(text("other_vault")) { save?.retry(otherVault = true) }
        buttons {
            if (password == null) main(text("close")) { close() } else plain(text("discard")) { close() }
            if (step.retry) main(text("retry")) { save?.retry() }
        }
    }

    private fun LinearLayout.buttons(add: LinearLayout.() -> Unit) = addView(LinearLayout(context).apply {
        gravity = Gravity.END or Gravity.CENTER_VERTICAL
        setPadding(0, dp(8), 0, 0)
        add()
    })
}
