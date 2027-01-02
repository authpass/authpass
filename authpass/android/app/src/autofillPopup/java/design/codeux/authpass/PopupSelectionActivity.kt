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
import android.text.TextUtils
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
import design.codeux.authpass.AppPermissions.State
import java.lang.ref.WeakReference

class PopupSelectionActivity : Activity() {
    private val app get() = application as PopupApplication
    private var search: PopupSearch? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        requestWindowFeature(Window.FEATURE_NO_TITLE)
        window.protectScreen()
        setResult(RESULT_CANCELED, Intent().putExtras(Bundle.EMPTY))
        if (Build.VERSION.SDK_INT < 31) return finish()
        val width = resources.configuration.screenWidthDp
        window.setLayout(dp(minOf(328, width - 32)), WindowManager.LayoutParams.WRAP_CONTENT)
        window.setBackgroundDrawable(rounded(R.color.popup_background, 20))
        window.setDimAmount(0.44f)
        window.decorView.importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
        window.decorView.importantForContentCapture = View.IMPORTANT_FOR_CONTENT_CAPTURE_NO_EXCLUDE_DESCENDANTS
        val plans = runCatching {
            intent.getParcelableExtra<AssistStructure>(AutofillManager.EXTRA_ASSIST_STRUCTURE)
                ?.let { popupPlans(it) }
        }.getOrNull().orEmpty()
        val token = intent.dataString
        val unlock = app.unlock?.takeIf { it.token == token }
        val menu = app.menu?.takeIf { token in it.tokens }
        val request = unlock?.let { RowRequest(it.plan, it.started, app.canUnlock(it)) }
            ?: menu?.let { RowRequest(it.plan, it.selecting, app.valid(it.id) && !it.consumed) }
        val shown = app.shownRows.find(token, SystemClock.elapsedRealtime())
        // Android doesn't say here which field had the focus. The form can be for a
        // login and for a code, so take the one that the row was made for.
        val actual = plans.firstOrNull { it == request?.plan || it == shown?.plan }
        when (RowTap.of(request, shown?.plan, actual)) {
            RowTap.IGNORE -> {
                Log.i(TAG, "tap ignored")
                return finish()
            }
            RowTap.OLD -> return continueOldRow(shown!!)
            RowTap.CONTINUE -> Unit
        }
        if (unlock != null) return startUnlock(unlock)
        menu!!
        app.selection = WeakReference(this)
        menu.selecting = true
        val index = menu.tokens.indexOf(token)
        if (index == menu.rows.lastIndex) return search(menu)
        menu.next?.let {
            if (!app.split.valid(menu.plan, it)) return search(menu)
            return find(menu, it.login, it)
        }
        val saved = if (menu.plan.site == null) "androidapp://${menu.data["target"]}" else ""
        val choice = Selection(index, menu.labels[index], saved,
            verified = menu.verified(index), permit = menu.permit(index))
        choose(menu, choice)
    }

    /** Fills without a question if the login is saved for exactly this website,
     * or always allowed in this app. Not for an old row, see [continueOldRow]. */
    private fun choose(menu: Menu, choice: Selection) {
        val allowed = app.permissions.check(menu.plan, choice.permit) == State.ALLOWED
        if (choice.verified || allowed) resolve(menu, choice, confirmed = false) else confirm(menu, choice)
    }

    private fun startUnlock(offer: UnlockOffer) {
        app.startUnlock(offer)
        // Never pass the AssistStructure or caller extras to Flutter.
        val picker = if (offer.plan.httpAuth) HttpAuthUnlockActivity::class.java else PopupUnlockActivity::class.java
        startActivity(Intent(this, picker)
            .addFlags(Intent.FLAG_ACTIVITY_FORWARD_RESULT)
            .putExtra("request", offer.id))
        finish()
    }

    /** Android still shows rows whose request is over, or which were used
     * before. Start over with the login that was tapped. The app with the form
     * could have sent this tap, so it always leads to a question. */
    private fun continueOldRow(row: ShownRows.Row<PopupPlan>) {
        if (app.selection.get() != null) return finish()
        Log.i(TAG, "old row")
        val id = app.begin()
        fun unlock() {
            app.selection.clear()
            val offer = app.offerUnlock(id, row.plan, row.login, old = true) ?: return finish()
            startUnlock(offer)
        }
        if (!app.valid(id)) return unlock()
        app.selection = WeakReference(this)
        val first = FirstReply { isFinishing || isDestroyed }
        val timeout = Runnable { if (first.claim()) unlock() }
        app.handler.postDelayed(timeout, 1000)
        app.matches(id, row.plan, previews = false) { data ->
            app.handler.removeCallbacks(timeout)
            if (!first.claim()) return@matches
            if (data == null) return@matches unlock()
            if (data.isRefused) return@matches finish()
            val menu = Menu(id, row.plan, data, emptyList())
            app.publish(menu)
            menu.selecting = true
            if (row.login == null) search(menu, old = true) else find(menu, row.login)
        }
    }

    private fun find(menu: Menu, login: String, next: NextLogin? = null) {
        val revision = ++menu.revision
        val timeout = Runnable { finish() }
        app.handler.postDelayed(timeout, 1000)
        val args = mapOf("id" to menu.id, "revision" to revision, "login" to login,
            "loginKey" to app.loginKey, "account" to next?.account)
        app.call(menu.id, "find", args) { reply ->
            app.handler.removeCallbacks(timeout)
            if (isFinishing || isDestroyed) return@call
            if (!app.valid(menu.id)) return@call finish()
            val found = (reply?.get("rows") as? List<*>)?.singleOrNull() as? Map<*, *>
                // It was deleted, or is for another app or website now.
                ?: return@call search(menu, old = true)
            val choice = Selection(0, found["label"] as String, found["saved"] as String, revision, found["user"] as? String,
                verified = found["verified"] == true && menu.plan.isSavedIn(found["addresses"]),
                permit = found["permit"] as? String)
            if (next != null && next.linked && app.split.valid(menu.plan, next)) {
                resolve(menu, choice, confirmed = true, next = next)
            } else {
                confirm(menu, choice)
            }
        }
    }

    private fun search(menu: Menu, old: Boolean = false) {
        val panel = PopupSearch(this, menu) { choice ->
            if (!app.valid(menu.id) || choice.revision != menu.revision) return@PopupSearch finish()
            getSystemService(InputMethodManager::class.java)
                .hideSoftInputFromWindow(window.decorView.windowToken, 0)
            search?.dispose()
            search = null
            if (old) confirm(menu, choice) else choose(menu, choice)
        }
        search = panel
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE or
            WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE)
        // A long requester and the keyboard can use the whole height
        // in landscape. Let the input and results scroll together.
        setContentView(ScrollView(this).apply { addView(panel) })
    }

    private fun confirm(menu: Menu, choice: Selection) {
        val data = menu.data
        val state = app.permissions.check(menu.plan, choice.permit)
        val padding = dp(18)
        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(padding, dp(10), padding, padding)
            heading(data["title"] as String, data["cancel"] as String) { finish() }
            val user = caption(choice.user.orEmpty(), 15f).apply {
                setPaddingRelative(dp(34), 0, 0, dp(10))
                visibility = if (choice.user == null) View.GONE else View.VISIBLE
            }
            val name = caption(choice.label, 17f)
            for (text in listOf(name, user)) {
                text.maxLines = 8
                text.ellipsize = TextUtils.TruncateAt.END
                // So that TalkBack also reads the whole names.
                text.accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
            }
            addView(name.apply {
                setTypeface(typeface, Typeface.BOLD)
                val key = context.getDrawable(R.drawable.ic_logo)?.apply {
                    setBounds(0, 0, dp(22), dp(22))
                }
                setCompoundDrawablesRelative(key, null, null, null)
                compoundDrawablePadding = dp(12)
                setPadding(0, dp(10), 0, dp(10))
            })
            addView(user)
            // A suggestion only had a part of the names. They follow at once.
            if (choice.revision == null) app.call(menu.id, "names", mapOf("id" to menu.id, "index" to choice.index)) {
                name.text = it?.get("label") as? String ?: return@call
                user.text = it?.get("user") as? String ?: return@call
                user.visibility = View.VISIBLE
            }
            detail(choice.icon, data["destination"] as String, menu.destinations(choice))
            recipient(menu)
            val warning = when {
                state == State.CHANGED -> "changedWarning"
                // Only an old row asks although there is no doubt about the match.
                choice.verified || state == State.ALLOWED -> "oldWarning"
                else -> "warning"
            }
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
            // A website is added to the login, an app is allowed on this device.
            val offered = if (menu.plan.site != null) choice.canRemember else
                state != State.ALLOWED && choice.permit != null && app.permissions.canAllow(menu.plan)
            val always = if (offered) CheckBox(context).apply {
                text = data["always"] as String
                textSize = 14f
                minHeight = dp(48)
                setTypeface(typeface, Typeface.BOLD)
                isSaveEnabled = false
                filterTouchesWhenObscured = true
            } else null
            if (always != null) {
                addView(always)
                addView(caption(data["alwaysHint"] as String, 13f, R.color.popup_secondary).apply {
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
                    always?.setOnCheckedChangeListener { _, checked ->
                        text = data[if (checked) "shareAlways" else "share"] as String
                    }
                    setOnClickListener {
                        isEnabled = false
                        always?.isEnabled = false
                        resolve(menu, choice, confirmed = true, always = always?.isChecked == true)
                    }
                })
            })
        }
        setContentView(ScrollView(this).apply { addView(content) })
    }

    private fun resolve(
        menu: Menu, choice: Selection, confirmed: Boolean, always: Boolean = false, next: NextLogin? = null,
    ) {
        val revision = choice.revision
        val remember = always && choice.canRemember
        if (!app.valid(menu.id) || menu.consumed || isFinishing) return finish()
        if (revision != null && menu.revision != revision) return finish()
        menu.consumed = true
        val timeout = Runnable { finish() }
        app.handler.postDelayed(timeout, 1000)
        val args = mutableMapOf<String, Any>("id" to menu.id, "index" to choice.index)
        if (revision != null) {
            args["revision"] = revision
            args["confirmed"] = confirmed
            args["remember"] = remember
        }
        val method = if (revision == null) "resolve" else "resolveSearch"
        app.call(menu.id, method, args) { values ->
            app.handler.removeCallbacks(timeout)
            if (isFinishing || isDestroyed) return@call
            if (!app.valid(menu.id)) return@call finish()
            // A manual result's label belongs only in the private window.
            val item = if (revision == null) menu.rows[choice.index] else menu.rows.last()
            val result = fillResult(menu.plan, item, values) ?: return@call finish()
            if (app.valid(menu.id) && (next == null || app.split.valid(menu.plan, next))) {
                setResult(RESULT_OK, result)
                app.split.filled(menu.plan, values)
                Log.i(TAG, "returned")
                // First, because the vault may refuse the link.
                if (always) choice.permit?.let { app.permissions.allow(menu.plan, it) }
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
    val dataset = Dataset.Builder(row(item))
    // Everything that was planned, or nothing.
    val planned = listOf("username" to plan.username, "password" to plan.password, "code" to plan.code)
    for ((name, field) in planned) {
        if (field == null) continue
        val value = (values?.get(name) as? String)?.takeIf { it.isNotEmpty() } ?: return null
        dataset.setValue(field, AutofillValue.forText(value))
    }
    return Intent()
        .putExtra(AutofillManager.EXTRA_AUTHENTICATION_RESULT, dataset.build())
        .putExtra(AutofillManager.EXTRA_AUTHENTICATION_RESULT_EPHEMERAL_DATASET, true)
}
