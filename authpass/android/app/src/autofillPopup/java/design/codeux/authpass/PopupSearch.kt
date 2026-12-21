package design.codeux.authpass

import android.app.Activity
import android.text.Editable
import android.text.InputFilter
import android.text.InputType
import android.text.TextWatcher
import android.view.Gravity
import android.view.inputmethod.EditorInfo
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

internal data class Selection(
    val index: Int,
    val label: String,
    val saved: String,
    val revision: Int? = null,
    val canRemember: Boolean = false
)

internal fun Menu.recipient(): String {
    val requester = "${data["requester"]}\n${plan.activity.packageName}"
    return if (plan.site == null) requester else "$requester\n${data["claim"]}\n${data["target"]}"
}

/** Search stays in the authenticated activity. Never use Android's searchable
 * history or the recipient's text as a query. */
internal class PopupSearch(
    private val activity: Activity,
    private val menu: Menu,
    private val choose: (Selection) -> Unit
) : LinearLayout(activity) {
    private val app = activity.application as PopupApplication
    private val input = EditText(context)
    private val results = LinearLayout(context)
    private val scroll = ScrollView(context)
    private val padding = (16 * resources.displayMetrics.density).toInt()
    private var disposed = false
    private val search = Runnable { query() }
    private val timeout = Runnable { activity.finish() }

    init {
        orientation = VERTICAL
        setPadding(padding, padding, padding, padding)
        addView(TextView(context).apply {
            text = menu.data["search"] as String
            textSize = 20f
        })
        addView(TextView(context).apply {
            text = menu.recipient()
            setPadding(0, padding / 2, 0, padding / 2)
        })
        input.apply {
            hint = menu.data["hint"] as String
            isSingleLine = true
            isSaveEnabled = false
            importantForAutofill = IMPORTANT_FOR_AUTOFILL_NO
            filters = arrayOf(InputFilter.LengthFilter(128))
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            imeOptions = EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING or
                EditorInfo.IME_FLAG_NO_EXTRACT_UI or EditorInfo.IME_ACTION_DONE
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence, start: Int, count: Int, after: Int) {}
                override fun onTextChanged(s: CharSequence, start: Int, before: Int, count: Int) {}
                override fun afterTextChanged(s: Editable) {
                    if (disposed) return
                    menu.revision++
                    results.removeAllViews()
                    scroll.scrollTo(0, 0)
                    cancelPending()
                    if (s.isNotBlank()) app.handler.postDelayed(search, 150)
                }
            })
        }
        addView(input)
        results.orientation = VERTICAL
        scroll.addView(results)
        addView(scroll, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT, 1f))
        addView(Button(context).apply {
            text = menu.data["cancel"] as String
            setOnClickListener { activity.finish() }
        }, LayoutParams(LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT).apply {
            gravity = Gravity.END
        })
    }

    override fun onWindowFocusChanged(hasWindowFocus: Boolean) {
        super.onWindowFocusChanged(hasWindowFocus)
        if (hasWindowFocus && !disposed && input.requestFocus()) {
            input.windowInsetsController?.show(android.view.WindowInsets.Type.ime())
        }
    }

    private fun query() {
        if (disposed || activity.isFinishing) return
        val revision = menu.revision
        val args = mapOf("id" to menu.id, "revision" to revision, "query" to input.text.toString())
        app.handler.postDelayed(timeout, 1500)
        app.call(menu.id, "search", args) { reply ->
            if (disposed || revision != menu.revision || activity.isFinishing) return@call
            app.handler.removeCallbacks(timeout)
            if (!app.valid(menu.id) || reply == null || reply["revision"] != revision) {
                return@call activity.finish()
            }
            val rows = reply["rows"] as? List<*> ?: return@call activity.finish()
            rows.forEachIndexed { index, item ->
                val row = item as? Map<*, *> ?: return@call activity.finish()
                val label = row["label"] as? String ?: return@call activity.finish()
                val saved = row["saved"] as? String ?: return@call activity.finish()
                val choice = Selection(
                    index, label, saved.ifEmpty { menu.data["unknown"] as String }, revision,
                    canRemember = menu.plan.site == null && row["canRemember"] == true
                )
                results.addView(Button(context).apply {
                    isAllCaps = false
                    gravity = Gravity.START or Gravity.CENTER_VERTICAL
                    filterTouchesWhenObscured = true
                    text = "$label\n${choice.saved}"
                    setOnClickListener {
                        if (!disposed && !activity.isFinishing && revision == menu.revision) choose(choice)
                    }
                })
            }
            if (reply["refine"] == true || rows.isEmpty()) {
                results.addView(TextView(context).apply {
                    text = menu.data[if (reply["refine"] == true) "refine" else "empty"] as String
                    setPadding(0, padding, 0, padding)
                })
            }
        }
    }

    private fun cancelPending() {
        app.handler.removeCallbacks(search)
        app.handler.removeCallbacks(timeout)
    }

    fun dispose() {
        disposed = true
        cancelPending()
        input.text.clear()
        results.removeAllViews()
    }
}
