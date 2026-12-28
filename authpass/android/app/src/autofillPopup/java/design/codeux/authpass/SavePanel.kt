package design.codeux.authpass

import android.app.Activity
import android.app.AlertDialog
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

private const val SAVED_MS = 5_000
private const val UNDO_MS = 8_000

/** A small window with a [SavePanel], which nobody can photograph or read. */
internal fun Window.holdSavePanel() {
    addFlags(WindowManager.LayoutParams.FLAG_SECURE)
    setLayout(context.dp(minOf(328, context.resources.configuration.screenWidthDp - 32)),
        WindowManager.LayoutParams.WRAP_CONTENT)
    setBackgroundDrawable(context.rounded(R.color.popup_background, 20))
    setDimAmount(0.44f)
    setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
    decorView.importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
    decorView.importantForContentCapture = View.IMPORTANT_FOR_CONTENT_CAPTURE_NO_EXCLUDE_DESCENDANTS
}

/** Draws one [PendingSave], and logins that were lost before. [save] is null if only
 * those are left to tell. */
internal class SavePanel(
    private val activity: Activity,
    private val save: PendingSave?,
    private val unlock: () -> Unit,
    private val close: () -> Unit,
) {
    private val app = activity.application as PopupApplication
    private val lost = app.saves.lost()
    private val closeSaved = Runnable { close() }
    private var discard: AlertDialog? = null

    val isEmpty get() = save == null && lost.isEmpty()

    /** Whether somebody can see it. */
    var resumed = false
        set(value) {
            field = value
            if (!value) {
                save?.cancelCopy()
                discard?.dismiss()
                discard = null
            }
            report()
        }

    /** Back or a tap on the close icon must not silently lose the only copy. */
    fun requestClose() {
        if (save?.login == null || (save.step !== SaveStep.Locked && save.step !is SaveStep.Failed)) return close()
        if (!resumed || discard != null) return
        save.cancelCopy()
        val dialog = AlertDialog.Builder(activity)
            .setMessage(text("confirm_discard"))
            .setNegativeButton(text("cancel"), null)
            .setPositiveButton(text("discard")) { current, _ ->
                if (resumed && discard === current) close()
            }
            .create()
        dialog.window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        dialog.setOnDismissListener { if (discard === dialog) discard = null }
        discard = dialog
        dialog.show()
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).filterTouchesWhenObscured = true
    }

    /** The user is done with it. */
    fun forgetLost() = app.saves.forget(lost.map { it.id })

    /** Something counts as reported only if somebody can see it. */
    fun report() {
        app.handler.removeCallbacks(closeSaved)
        if (!resumed) return
        save?.shown()
        val step = save?.step
        if (step !is SaveStep.Done) return
        // Other logins that were lost need more time.
        if (!step.saved || lost.isNotEmpty()) return
        val delay = activity.getSystemService(AccessibilityManager::class.java).getRecommendedTimeoutMillis(
            if (step.login == null) SAVED_MS else UNDO_MS, AccessibilityManager.FLAG_CONTENT_TEXT or AccessibilityManager.FLAG_CONTENT_CONTROLS)
        app.handler.postDelayed(closeSaved, delay.toLong())
    }

    private fun text(key: String) = activity.saveText(save?.texts ?: emptyMap<Any, Any>(), key)

    fun view(): View {
        discard?.dismiss()
        discard = null
        val step = save?.step
        val padding = activity.dp(18)
        return ScrollView(activity).apply {
            addView(LinearLayout(context).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(padding, context.dp(10), padding, padding)
                val failed = step is SaveStep.Failed || step == null && lost.any { !it.saved }
                val title = if (failed) "failed" else "title"
                // Nobody can take back what is being written.
                val stop = if (save?.writing == true) null else text(if (step is SaveStep.Done || step is SaveStep.UndoFailed) "close" else "cancel")
                heading(text(title), stop) { requestClose() }
                save?.let { target(it) }
                when (step) {
                    SaveStep.Working -> working()
                    SaveStep.Locked -> locked()
                    SaveStep.AskUsername -> askUsername()
                    is SaveStep.AskVault -> askVault(step.vaults)
                    is SaveStep.AskUpdate -> askUpdate(step)
                    is SaveStep.Done -> done(step)
                    is SaveStep.UndoFailed -> undoFailed(step)
                    is SaveStep.Failed -> failed(step)
                    null -> Unit
                }
                lost.forEach { login ->
                    val time = DateUtils.formatDateTime(context, login.time,
                        DateUtils.FORMAT_SHOW_DATE or DateUtils.FORMAT_SHOW_TIME or DateUtils.FORMAT_ABBREV_ALL)
                    message(text(if (login.saved) "late" else "lost").replace("{time}", time))
                }
                if (step == null || step is SaveStep.Done && step.login == null) buttons { main(text("close")) { close() } }
            })
        }
    }

    private fun LinearLayout.target(save: PendingSave) {
        val requester = save.requester ?: return
        if (save.site != null) {
            detail(R.drawable.popup_web, text("website"), save.site)
        } else {
            detail(R.drawable.popup_app, text("app"), requester, app.permissions.name(requester))
        }
    }

    private fun LinearLayout.message(value: String) = addView(context.caption(value, 15f).apply {
        setPadding(0, context.dp(8), 0, context.dp(8))
        accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
    })

    private fun LinearLayout.working() = addView(LinearLayout(context).apply {
        gravity = Gravity.CENTER_VERTICAL
        setPadding(0, context.dp(12), 0, context.dp(12))
        addView(ProgressBar(context),
            LayoutParams(context.dp(24), context.dp(24)).apply { marginEnd = context.dp(12) })
        addView(context.caption(text("saving"), 15f))
    })

    private fun LinearLayout.locked() {
        message(text("locked"))
        copy()
        buttons { main(text("unlock")) { unlock() } }
    }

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
                    // Android doesn't count the keyboard on the screen.
                    activity.onUserInteraction()
                }
            })
        }
    }

    private fun LinearLayout.askVault(vaults: List<PasskeyVault>) {
        addView(context.caption(text("vault"), 13f, R.color.popup_secondary).apply {
            setPadding(0, context.dp(8), 0, 0)
        })
        vaults.forEach { vault -> plain(vault.name) { save?.answerVault(vault) } }
    }

    /** Always shows which entry it is, because its password is replaced. */
    private fun LinearLayout.askUpdate(step: SaveStep.AskUpdate) {
        val accounts = step.accounts
        // It would look as if the button did nothing.
        if (step.again) message(text("changed"))
        message(text(if (accounts.size > 1) "several" else "known"))
        accounts.forEach { account ->
            val details = facts(account)
            buttons {
                if (accounts.size == 1) plain(text("cancel")) { close() }
                main(text("update")) { save?.answerUpdate(account) }.apply {
                    // Whoever only hears the buttons can't tell them apart otherwise.
                    if (accounts.size > 1) contentDescription =
                        (listOf(text("update")) + details).joinToString()
                }
            }
        }
        if (accounts.size > 1) buttons { plain(text("cancel")) { close() } }
    }

    private fun LinearLayout.facts(account: KnownAccount): List<String> {
        val facts = listOf("entry" to account.title, "username" to account.username,
            "place" to account.vault.name).filter { it.second.isNotBlank() }
        facts.forEach { (name, value) -> fact(text(name), value) }
        return facts.map { it.second }
    }

    private fun LinearLayout.done(step: SaveStep.Done) {
        message(step.message)
        if (step.login != null) buttons {
            plain(text("undo")) { save?.undo() }
            if (step.editable) plain(text("edit")) { save?.edit() }
        }
    }

    private fun LinearLayout.undoFailed(step: SaveStep.UndoFailed) {
        message(step.message)
        step.login?.let { facts(it) }
        buttons {
            if (step.retry) plain(text("close")) { close() } else main(text("close")) { close() }
            if (step.retry) main(text("retry")) { save?.undo() }
        }
    }

    private fun LinearLayout.fact(name: String, value: String) {
        addView(context.caption(name, 13f, R.color.popup_secondary).apply {
            setPadding(0, context.dp(8), 0, 0)
        })
        addView(context.caption(value, 15f))
    }

    private fun LinearLayout.failed(step: SaveStep.Failed) {
        message(step.message)
        val copies = copy()
        if (step.otherVault) plain(text("other_vault")) { save?.retry(otherVault = true) }
        buttons {
            if (copies) plain(text("discard")) { requestClose() } else main(text("close")) { close() }
            if (step.retry) main(text("retry")) { save?.retry() }
        }
    }

    /** The website may have accepted the password, so nobody may lose it here. */
    private fun LinearLayout.copy(): Boolean {
        if (save?.login == null) return false
        val hint = context.caption(text("copy_unavailable"), 15f).apply {
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
            visibility = View.GONE
        }
        addView(hint)
        plain(text("copy")) {
            hint.visibility = View.GONE
            save.copyPassword(activity, text("copy")) { hint.visibility = View.VISIBLE }
        }
        return true
    }

    private fun LinearLayout.buttons(add: LinearLayout.() -> Unit) = addView(LinearLayout(context).apply {
        gravity = Gravity.END or Gravity.CENTER_VERTICAL
        setPadding(0, context.dp(8), 0, 0)
        add()
    })
}
