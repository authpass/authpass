package design.codeux.authpass

import android.app.Activity
import android.graphics.drawable.ColorDrawable
import android.text.Editable
import android.text.InputFilter
import android.text.InputType
import android.text.TextUtils
import android.text.TextWatcher
import android.view.Gravity
import android.view.LayoutInflater
import android.view.inputmethod.EditorInfo
import android.widget.EditText
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView

internal data class Selection(
    val index: Int,
    val label: String,
    val saved: String,
    val revision: Int? = null,
    /** Only for the windows of AuthPass. Android gets a part of it in [label] of a suggestion. */
    val user: String? = null,
    /** The app or website can be added to this login in the vault. */
    val canRemember: Boolean = false,
    /** Saved for exactly the website that asks. */
    val verified: Boolean = false,
    /** For [AppPermissions]. Null for a website, and for a login which can't be allowed. */
    val permit: String? = null,
)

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
    private val padding = context.dp(16)
    private var disposed = false
    private val search = Runnable { query() }
    private val timeout = Runnable { activity.finish() }

    init {
        orientation = VERTICAL
        setPadding(padding, padding / 2, padding, padding)
        heading(menu.data["search"] as String, menu.data["cancel"] as String) { activity.finish() }
        recipient(menu)
        val clear = context.dismissIcon(menu.data["clear"] as String) {
            input.text.clear()
            input.requestFocus()
            input.windowInsetsController?.show(android.view.WindowInsets.Type.ime())
        }.apply { visibility = INVISIBLE }
        input.apply {
            background = null
            setPaddingRelative(context.dp(14), 0, 0, 0)
            setCompoundDrawablesRelativeWithIntrinsicBounds(R.drawable.popup_search, 0, 0, 0)
            compoundDrawablePadding = context.dp(10)
            textSize = 16f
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
                    clear.visibility = if (s.isEmpty()) INVISIBLE else VISIBLE
                    menu.revision++
                    results.removeAllViews()
                    cancelPending()
                    if (s.isNotBlank()) app.handler.postDelayed(search, 150)
                }
            })
        }
        addView(LinearLayout(context).apply {
            background = context.rounded(R.color.popup_surface, 14)
            gravity = Gravity.CENTER_VERTICAL
            addView(input, LayoutParams(0, LayoutParams.WRAP_CONTENT, 1f))
            addView(clear)
        }, LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.WRAP_CONTENT).apply {
            topMargin = context.dp(6)
            bottomMargin = context.dp(8)
        })
        results.orientation = VERTICAL
        results.dividerDrawable = object : ColorDrawable(context.getColor(R.color.popup_surface)) {
            override fun getIntrinsicHeight() = context.dp(1)
        }
        results.showDividers = SHOW_DIVIDER_MIDDLE
        addView(results)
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
                    index, label, saved, revision, row["user"] as? String,
                    canRemember = row["canRemember"] == true,
                    verified = row["verified"] == true && menu.plan.isSavedIn(row["addresses"]),
                    permit = row["permit"] as? String,
                )
                val view = LayoutInflater.from(context).inflate(R.layout.popup_row, results, false)
                results.addView(view.apply {
                    setPaddingRelative(0, paddingTop, 0, paddingBottom)
                    val attr = android.util.TypedValue()
                    context.theme.resolveAttribute(android.R.attr.selectableItemBackground, attr, true)
                    setBackgroundResource(attr.resourceId)
                    findViewById<ImageView>(R.id.popup_icon).setImageResource(choice.icon)
                    findViewById<TextView>(R.id.popup_label).apply {
                        text = label
                        maxLines = 4
                        ellipsize = TextUtils.TruncateAt.END
                    }
                    findViewById<TextView>(R.id.popup_user).apply {
                        text = choice.user
                        maxLines = 2
                        ellipsize = TextUtils.TruncateAt.END
                        visibility = if (choice.user == null) GONE else VISIBLE
                    }
                    findViewById<TextView>(R.id.popup_detail).text = menu.destinations(choice)
                    filterTouchesWhenObscured = true
                    isFocusable = true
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
