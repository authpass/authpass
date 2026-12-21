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
import android.view.WindowManager
import android.view.autofill.AutofillManager
import android.view.autofill.AutofillValue
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import java.lang.ref.WeakReference

class PopupSelectionActivity : Activity() {
    private val app get() = application as PopupApplication

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        setResult(RESULT_CANCELED, Intent().putExtras(Bundle.EMPTY))
        if (Build.VERSION.SDK_INT < 31) return finish()
        val menu = app.menu ?: return finish()
        val index = menu.tokens.indexOf(intent.dataString)
        if (index < 0 || !app.valid(menu.id) || menu.selecting || menu.consumed) return finish()
        val actual = runCatching {
            intent.getParcelableExtra<AssistStructure>(AutofillManager.EXTRA_ASSIST_STRUCTURE)
                ?.let { popupPlan(it) }
        }.getOrNull()
        if (actual != menu.plan) {
            Log.i(TAG, "scope rejected")
            return finish()
        }
        app.selection = WeakReference(this)
        menu.selecting = true
        if (menu.plan.site != null) return resolve(menu, index)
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
                text = "${menu.labels[index]}\n\n${data["requester"]}\n${menu.plan.activity.packageName}" +
                    "\n\n${data["destination"]}\nandroidapp://${data["target"]}\n\n${data["warning"]}"
            })
            addView(LinearLayout(context).apply {
                gravity = Gravity.END
                addView(Button(context).apply {
                    text = data["cancel"] as String
                    setOnClickListener { finish() }
                })
                addView(Button(context).apply {
                    text = data["share"] as String
                    filterTouchesWhenObscured = true
                    setOnClickListener {
                        isEnabled = false
                        resolve(menu, index)
                    }
                })
            })
        }
        setContentView(ScrollView(this).apply { addView(content) })
    }

    private fun resolve(menu: Menu, index: Int) {
        if (!app.valid(menu.id) || menu.consumed || isFinishing) return finish()
        menu.consumed = true
        val timeout = Runnable { finish() }
        app.handler.postDelayed(timeout, 1000)
        app.call(menu.id, "resolve", mapOf("id" to menu.id, "index" to index)) { values ->
            app.handler.removeCallbacks(timeout)
            if (isFinishing || isDestroyed) return@call
            if (!app.valid(menu.id)) return@call finish()
            val password = values?.get("password") as? String ?: return@call finish()
            val dataset = Dataset.Builder(row(menu.labels[index]))
            menu.plan.username?.let {
                val username = values["username"] as? String ?: return@call finish()
                dataset.setValue(it, AutofillValue.forText(username))
            }
            dataset.setValue(menu.plan.password, AutofillValue.forText(password))
            if (app.valid(menu.id)) {
                setResult(RESULT_OK, Intent()
                    .putExtra(AutofillManager.EXTRA_AUTHENTICATION_RESULT, dataset.build())
                    .putExtra(AutofillManager.EXTRA_AUTHENTICATION_RESULT_EPHEMERAL_DATASET, true))
                Log.i(TAG, "returned")
            }
            finish()
        }
    }

    override fun onDestroy() {
        if (app.selection.get() === this) {
            app.selection.clear()
            app.menu?.selecting = false
        }
        super.onDestroy()
    }
}
