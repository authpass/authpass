@file:Suppress("DEPRECATION")

package design.codeux.authpass

import android.app.Activity
import android.app.assist.AssistStructure
import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.Typeface
import android.graphics.drawable.RippleDrawable
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.service.autofill.Dataset
import android.util.Log
import android.view.Gravity
import android.view.View
import android.view.Window
import android.view.WindowManager
import android.view.autofill.AutofillManager
import android.view.autofill.AutofillValue
import android.view.inputmethod.InputMethodManager
import android.widget.Button
import android.widget.CheckBox
import android.widget.LinearLayout
import android.widget.ScrollView
import java.lang.ref.WeakReference

class PopupSelectionActivity : Activity() {
    private val app get() = application as PopupApplication
    private var search: PopupSearch? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        requestWindowFeature(Window.FEATURE_NO_TITLE)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        setResult(RESULT_CANCELED, Intent().putExtras(Bundle.EMPTY))
        if (Build.VERSION.SDK_INT < 31) return finish()
        val width = resources.configuration.screenWidthDp
        window.setLayout(dp(minOf(328, width - 32)), WindowManager.LayoutParams.WRAP_CONTENT)
        window.setBackgroundDrawable(rounded(R.color.popup_background, 20))
        window.setDimAmount(0.44f)
        window.decorView.importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
        window.decorView.importantForContentCapture = View.IMPORTANT_FOR_CONTENT_CAPTURE_NO_EXCLUDE_DESCENDANTS
        val actual = runCatching {
            intent.getParcelableExtra<AssistStructure>(AutofillManager.EXTRA_ASSIST_STRUCTURE)
                ?.let { popupPlan(it) }
        }.getOrNull()
        val token = intent.dataString
        val unlock = app.unlock?.takeIf { it.token == token }
        val menu = app.menu?.takeIf { token in it.tokens }
        if (unlock?.started == true || menu?.selecting == true) return finish()
        val current = when {
            unlock != null && app.canUnlock(unlock) -> unlock.plan
            menu != null && app.valid(menu.id) && !menu.consumed -> menu.plan
            else -> return continueOldRow(token, actual)
        }
        if (actual != current) {
            Log.i(TAG, "scope rejected")
            return finish()
        }
        if (unlock != null) return startUnlock(unlock)
        menu!!
        app.selection = WeakReference(this)
        menu.selecting = true
        val index = menu.tokens.indexOf(token)
        if (index == menu.labels.size) return search(menu)
        if (menu.plan.site != null) return resolve(menu, index)
        confirm(menu, Selection(index, menu.labels[index], "androidapp://${menu.data["target"]}"))
    }

    private fun startUnlock(offer: UnlockOffer) {
        app.startUnlock(offer)
        // Never pass the AssistStructure or caller extras to Flutter.
        startActivity(Intent(this, PopupUnlockActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_FORWARD_RESULT)
            .putExtra("request", offer.id))
        finish()
    }

    /** Android still shows rows whose request is over, or which were used
     * before. Start over with the login that was tapped. The app with the form
     * could have sent this tap, so it always leads to a question. */
    private fun continueOldRow(token: String?, actual: PopupPlan?) {
        val row = app.shownRows.find(token, SystemClock.elapsedRealtime()) ?: return finish()
        if (actual != row.plan) {
            Log.i(TAG, "old scope rejected")
            return finish()
        }
        if (app.selection.get() != null) return finish()
        Log.i(TAG, "old row")
        val id = app.begin()
        fun unlock() {
            app.selection.clear()
            val offer = app.offerUnlock(id, row.plan, row.login) ?: return finish()
            startUnlock(offer)
        }
        if (!app.valid(id)) return unlock()
        app.selection = WeakReference(this)
        var done = false
        val timeout = Runnable {
            done = true
            unlock()
        }
        app.handler.postDelayed(timeout, 1000)
        app.call(id, "matches", row.plan.arguments(id) +
            mapOf("previews" to false, "loginKey" to app.loginKey)) { data ->
            app.handler.removeCallbacks(timeout)
            if (done || isFinishing || isDestroyed) return@call
            if (data == null) return@call unlock()
            val menu = Menu(id, row.plan, data, emptyList())
            app.publish(menu)
            menu.selecting = true
            if (row.login == null) search(menu) else confirmOld(menu, row.login)
        }
    }

    private fun confirmOld(menu: Menu, login: String) {
        val revision = ++menu.revision
        val timeout = Runnable { finish() }
        app.handler.postDelayed(timeout, 1000)
        val args = mapOf("id" to menu.id, "revision" to revision, "login" to login, "loginKey" to app.loginKey)
        app.call(menu.id, "find", args) { reply ->
            app.handler.removeCallbacks(timeout)
            if (isFinishing || isDestroyed) return@call
            if (!app.valid(menu.id)) return@call finish()
            val found = (reply?.get("rows") as? List<*>)?.singleOrNull() as? Map<*, *>
                // It was deleted, or is for another app or website now.
                ?: return@call search(menu)
            confirm(menu, Selection(0, found["label"] as String, found["saved"] as String, revision), old = true)
        }
    }

    private fun search(menu: Menu) {
        val panel = PopupSearch(this, menu) { choice ->
            if (!app.valid(menu.id) || choice.revision != menu.revision) return@PopupSearch finish()
            getSystemService(InputMethodManager::class.java)
                .hideSoftInputFromWindow(window.decorView.windowToken, 0)
            search?.dispose()
            search = null
            confirm(menu, choice)
        }
        search = panel
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE or
            WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE)
        // A long requester and the keyboard can use the whole height
        // in landscape. Let the input and results scroll together.
        setContentView(ScrollView(this).apply { addView(panel) })
    }

    private fun confirm(menu: Menu, choice: Selection, old: Boolean = false) {
        val data = menu.data
        val padding = dp(18)
        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(padding, dp(10), padding, padding)
            heading(data["title"] as String, data["cancel"] as String) { finish() }
            addView(caption(choice.label, 17f).apply {
                setTypeface(typeface, Typeface.BOLD)
                val key = context.getDrawable(R.drawable.ic_logo)?.apply {
                    setBounds(0, 0, dp(22), dp(22))
                }
                setCompoundDrawablesRelative(key, null, null, null)
                compoundDrawablePadding = dp(12)
                setPadding(0, dp(10), 0, dp(10))
            })
            detail(choice.icon, data["destination"] as String, menu.destinations(choice))
            recipient(menu)
            // The website of an old row was verified. An app never is.
            val warning = if (old && menu.plan.site != null) "oldWarning" else "warning"
            addView(caption(data[warning] as String, 14f, R.color.popup_amber).apply {
                background = rounded(R.color.popup_warning_surface, 14)
                setPadding(dp(12), dp(12), dp(12), dp(12))
                setCompoundDrawablesRelativeWithIntrinsicBounds(R.drawable.popup_warning, 0, 0, 0)
                compoundDrawablePadding = dp(10)
            }, LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply {
                topMargin = dp(8)
                bottomMargin = dp(10)
            })
            val remember = if (choice.canRemember) CheckBox(context).apply {
                text = data["remember"] as String
                textSize = 14f
                minHeight = dp(48)
                setTypeface(typeface, Typeface.BOLD)
                isSaveEnabled = false
                filterTouchesWhenObscured = true
            } else null
            if (remember != null) {
                addView(remember)
                addView(caption(data["rememberHint"] as String, 13f, R.color.popup_secondary).apply {
                    setPaddingRelative(dp(36), 0, 0, dp(10))
                })
            }
            addView(LinearLayout(context).apply {
                gravity = Gravity.END or Gravity.CENTER_VERTICAL
                setPadding(0, dp(8), 0, 0)
                addView(Button(context, null, android.R.attr.borderlessButtonStyle).apply {
                    isAllCaps = false
                    setTextColor(getColor(R.color.popup_accent))
                    text = data["cancel"] as String
                    setOnClickListener { finish() }
                })
                addView(Button(context).apply {
                    isAllCaps = false
                    minHeight = dp(48)
                    background = RippleDrawable(
                        ColorStateList.valueOf(getColor(R.color.popup_on_accent) and 0x33FFFFFF),
                        rounded(R.color.popup_accent, 28), null)
                    setTextColor(getColor(R.color.popup_on_accent))
                    setPadding(dp(18), dp(10), dp(18), dp(10))
                    text = data["share"] as String
                    filterTouchesWhenObscured = true
                    remember?.setOnCheckedChangeListener { _, checked ->
                        text = data[if (checked) "shareAndRemember" else "share"] as String
                    }
                    setOnClickListener {
                        isEnabled = false
                        remember?.isEnabled = false
                        resolve(menu, choice.index, choice.revision, remember?.isChecked == true)
                    }
                })
            })
        }
        setContentView(ScrollView(this).apply { addView(content) })
    }

    private fun resolve(menu: Menu, index: Int, revision: Int? = null, remember: Boolean = false) {
        if (!app.valid(menu.id) || menu.consumed || isFinishing) return finish()
        if (revision != null && menu.revision != revision) return finish()
        menu.consumed = true
        val timeout = Runnable { finish() }
        app.handler.postDelayed(timeout, 1000)
        val args = mutableMapOf<String, Any>("id" to menu.id, "index" to index)
        if (revision != null) {
            args["revision"] = revision
            args["confirmed"] = true
            args["remember"] = remember
        }
        val method = if (revision == null) "resolve" else "resolveSearch"
        app.call(menu.id, method, args) { values ->
            app.handler.removeCallbacks(timeout)
            if (isFinishing || isDestroyed) return@call
            if (!app.valid(menu.id)) return@call finish()
            // A manual result's label belongs only in the private window.
            val item = if (revision == null) menu.rows[index] else menu.rows.last()
            val result = fillResult(menu.plan, item, values) ?: return@call finish()
            if (app.valid(menu.id)) {
                setResult(RESULT_OK, result)
                Log.i(TAG, "returned")
                if (remember) app.remember(menu)
            }
            finish()
        }
    }

    override fun onDestroy() {
        search?.dispose()
        if (app.selection.get() === this) {
            app.endSelection()
        }
        super.onDestroy()
    }
}

internal fun Activity.fillResult(plan: PopupPlan, item: PopupRow, values: Map<*, *>?): Intent? {
    val password = (values?.get("password") as? String)?.takeIf { it.isNotEmpty() } ?: return null
    val dataset = Dataset.Builder(row(item))
    plan.username?.let {
        val username = (values["username"] as? String)?.takeIf { it.isNotEmpty() } ?: return null
        dataset.setValue(it, AutofillValue.forText(username))
    }
    dataset.setValue(plan.password, AutofillValue.forText(password))
    return Intent()
        .putExtra(AutofillManager.EXTRA_AUTHENTICATION_RESULT, dataset.build())
        .putExtra(AutofillManager.EXTRA_AUTHENTICATION_RESULT_EPHEMERAL_DATASET, true)
}
