@file:Suppress("DEPRECATION")

package design.codeux.authpass

import android.app.Activity
import android.app.assist.AssistStructure
import android.content.Intent
import android.os.Build
import android.os.Bundle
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
import android.widget.TextView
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
        window.decorView.importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
        window.decorView.importantForContentCapture = View.IMPORTANT_FOR_CONTENT_CAPTURE_NO_EXCLUDE_DESCENDANTS
        val actual = runCatching {
            intent.getParcelableExtra<AssistStructure>(AutofillManager.EXTRA_ASSIST_STRUCTURE)
                ?.let { popupPlan(it) }
        }.getOrNull()
        val unlock = app.unlock
        if (unlock != null) {
            if (intent.dataString == unlock.token && actual == unlock.plan &&
                !unlock.started && app.canUnlock(unlock)) {
                app.startUnlock(unlock)
                // Never pass the AssistStructure or caller extras to Flutter.
                startActivity(Intent(this, PopupUnlockActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_FORWARD_RESULT)
                    .putExtra("request", unlock.id)
                    .putExtra("route", "/autofill"))
            }
            return finish()
        }
        val menu = app.menu ?: return finish()
        val index = menu.tokens.indexOf(intent.dataString)
        if (index < 0 || !app.valid(menu.id) || menu.selecting || menu.consumed) return finish()
        if (actual != menu.plan) {
            Log.i(TAG, "scope rejected")
            return finish()
        }
        app.selection = WeakReference(this)
        menu.selecting = true
        if (index == menu.labels.size) {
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
            setContentView(panel)
            return
        }
        if (menu.plan.site != null) return resolve(menu, index)
        confirm(menu, Selection(index, menu.labels[index], "androidapp://${menu.data["target"]}"))
    }

    private fun confirm(menu: Menu, choice: Selection) {
        val data = menu.data
        val padding = (20 * resources.displayMetrics.density).toInt()
        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(padding, padding, padding, padding)
            addView(TextView(context).apply {
                textSize = 20f
                text = data["title"] as String
            })
            addView(TextView(context).apply {
                textSize = 16f
                setPadding(0, padding, 0, padding)
                text = "${choice.label}\n\n${menu.recipient()}\n\n${data["destination"]}\n" +
                    "${choice.saved}\n\n${data["warning"]}"
            })
            val remember = if (choice.canRemember) CheckBox(context).apply {
                text = data["remember"] as String
                isSaveEnabled = false
                filterTouchesWhenObscured = true
            } else null
            if (remember != null) addView(remember)
            addView(LinearLayout(context).apply {
                if (remember != null) orientation = LinearLayout.VERTICAL
                gravity = Gravity.END
                addView(Button(context).apply {
                    text = data["cancel"] as String
                    setOnClickListener { finish() }
                })
                addView(Button(context).apply {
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
            val label = if (revision == null) menu.rows[index] else menu.rows.last()
            val result = fillResult(menu.plan, label, values) ?: return@call finish()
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

internal fun Activity.fillResult(plan: PopupPlan, label: String, values: Map<*, *>?): Intent? {
    val password = (values?.get("password") as? String)?.takeIf { it.isNotEmpty() } ?: return null
    val dataset = Dataset.Builder(row(label))
    plan.username?.let {
        val username = (values["username"] as? String)?.takeIf { it.isNotEmpty() } ?: return null
        dataset.setValue(it, AutofillValue.forText(username))
    }
    dataset.setValue(plan.password, AutofillValue.forText(password))
    return Intent()
        .putExtra(AutofillManager.EXTRA_AUTHENTICATION_RESULT, dataset.build())
        .putExtra(AutofillManager.EXTRA_AUTHENTICATION_RESULT_EPHEMERAL_DATASET, true)
}
