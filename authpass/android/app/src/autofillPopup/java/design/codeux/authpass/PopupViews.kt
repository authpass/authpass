package design.codeux.authpass

import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.Window
import android.view.WindowManager
import android.widget.Button
import android.widget.ImageButton
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.LinearLayout.LayoutParams
import android.widget.LinearLayout.LayoutParams.WRAP_CONTENT
import android.widget.TextView
import kotlin.math.roundToInt

/** Keeps a window of AutoFill out of screenshots and recordings, unless the
 * settings of AuthPass allow them. Call it before there is any content. */
internal fun Window.protectScreen() {
    val app = context.applicationContext as? PopupApplication
    if (app?.allowScreenshots != true) addFlags(WindowManager.LayoutParams.FLAG_SECURE)
}

internal fun Context.dp(value: Int) = (value * resources.displayMetrics.density).roundToInt()

internal fun Context.rounded(color: Int, radius: Int) = GradientDrawable().apply {
    setColor(getColor(color))
    cornerRadius = dp(radius).toFloat()
}

internal fun Context.caption(value: String, size: Float, color: Int = R.color.popup_text) =
    TextView(this).apply {
        text = value
        textSize = size
        setTextColor(context.getColor(color))
    }

internal fun Context.dismissIcon(description: String, action: () -> Unit) =
    ImageButton(this).apply {
        contentDescription = description
        setImageResource(R.drawable.popup_close)
        val attr = android.util.TypedValue()
        context.theme.resolveAttribute(android.R.attr.selectableItemBackgroundBorderless, attr, true)
        setBackgroundResource(attr.resourceId)
        filterTouchesWhenObscured = true
        setOnClickListener { action() }
        layoutParams = LayoutParams(context.dp(48), context.dp(48))
    }

internal fun LinearLayout.heading(title: String, cancel: String?, close: () -> Unit) {
    addView(LinearLayout(context).apply {
        gravity = Gravity.CENTER_VERTICAL
        addView(context.caption(title, 21f).apply {
            setTypeface(typeface, Typeface.BOLD)
            isAccessibilityHeading = true
        }, LayoutParams(0, WRAP_CONTENT, 1f))
        if (cancel != null) addView(context.dismissIcon(cancel, close))
    })
}

/** The button for what most people want. */
internal fun LinearLayout.main(label: String, action: () -> Unit) = Button(context).apply {
    isAllCaps = false
    minHeight = context.dp(48)
    background = RippleDrawable(
        ColorStateList.valueOf(context.getColor(R.color.popup_on_accent) and 0x33FFFFFF),
        context.rounded(R.color.popup_accent, 28), null)
    setTextColor(context.getColor(R.color.popup_on_accent))
    setPadding(context.dp(18), context.dp(10), context.dp(18), context.dp(10))
    text = label
    filterTouchesWhenObscured = true
    setOnClickListener { action() }
    this@main.addView(this)
}

internal fun LinearLayout.plain(label: String, action: () -> Unit) =
    Button(context, null, android.R.attr.borderlessButtonStyle).apply {
        isAllCaps = false
        setTextColor(context.getColor(R.color.popup_accent))
        text = label
        filterTouchesWhenObscured = true
        setOnClickListener { action() }
        this@plain.addView(this)
    }

/** [name] and [note] are on lines of their own, so that they can't look like a part
 * of [value]. */
internal fun LinearLayout.detail(
    icon: Int, title: String, value: String, name: String? = null, note: String? = null,
) {
    addView(LinearLayout(context).apply {
        gravity = Gravity.CENTER_VERTICAL
        setPadding(0, context.dp(6), 0, context.dp(8))
        addView(ImageView(context).apply { setImageResource(icon) },
            LayoutParams(context.dp(22), context.dp(22)).apply { marginEnd = context.dp(12) })
        addView(LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            addView(context.caption(title, 13f, R.color.popup_secondary))
            if (name != null) addView(context.caption(name, 15f).apply {
                isSingleLine = true
                ellipsize = TextUtils.TruncateAt.END
            })
            addView(context.caption(value, 15f).apply { textDirection = View.TEXT_DIRECTION_LTR })
            if (note != null) addView(context.caption(note, 15f))
        })
    })
}

internal fun LinearLayout.recipient(menu: Menu) {
    val app = menu.plan.activity.packageName
    val name = (context.applicationContext as PopupApplication).permissions.name(app)
    detail(R.drawable.popup_app, menu.data["requester"] as String, app, name)
    if (menu.plan.site != null) {
        // The browser shows the address of the page, so name both.
        detail(R.drawable.popup_web, menu.data["claim"] as String, menu.data["target"] as String,
            note = menu.data["embedded"] as? String)
    }
}

// A bare website can have exactly the same spelling as an Android package.
// Distinguish each line in text, including secondary links and TalkBack.
internal fun Selection.destinations(website: String, unknown: String): String {
    if (saved.isEmpty()) return unknown
    return saved.lines().joinToString("\n") {
        when {
            it.startsWith("androidapp://") -> it.removePrefix("androidapp://")
            it.contains("://") -> it
            else -> "$website · $it"
        }
    }
}

internal fun Menu.destinations(choice: Selection) =
    choice.destinations(data["website"] as String, data["unknown"] as String)

internal val Selection.icon: Int
    get() = when {
        saved.startsWith("androidapp://") -> R.drawable.popup_app
        saved.isEmpty() -> R.drawable.ic_logo
        else -> R.drawable.popup_web
    }
