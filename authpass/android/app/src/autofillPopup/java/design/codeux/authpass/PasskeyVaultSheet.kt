package design.codeux.authpass

import android.app.Activity
import android.app.Dialog
import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Outline
import android.graphics.Typeface
import android.graphics.drawable.RippleDrawable
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.view.ViewOutlineProvider
import android.view.WindowInsets
import android.view.WindowManager
import android.widget.Button
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import androidx.annotation.RequiresApi

/** Asks which vault a new passkey should go into. None is chosen in advance, as
 * that one could be wrong without being noticed. A tap on a vault is enough.
 *
 * [account] is chosen by the website, see [newPasskeyAccount]. */
@RequiresApi(34)
internal class PasskeyVaultSheet(
    activity: Activity,
    site: String,
    account: String,
    vaults: List<PasskeyVault>,
    choose: (PasskeyVault) -> Unit,
) : Dialog(activity, R.style.PasskeySheet) {
    init {
        val header = column(R.color.popup_brand).apply {
            addView(LinearLayout(context).apply {
                gravity = Gravity.CENTER_VERTICAL
                addView(ImageView(context).apply {
                    setImageResource(R.drawable.popup_key)
                    // A picture and not a direction.
                    layoutDirection = View.LAYOUT_DIRECTION_LTR
                }, LinearLayout.LayoutParams(dp(67), dp(48)))
                addView(View(context), LinearLayout.LayoutParams(0, 1, 1f))
                addView(context.dismissIcon(context.getString(android.R.string.cancel)) { cancel() }.apply {
                    imageTintList = ColorStateList.valueOf(context.getColor(R.color.popup_on_brand))
                })
            })
            add(context.getString(R.string.passkey_new_for), 15f, R.color.popup_on_brand_secondary, top = 14)
            // Never cut off: the end of an address says whose site it is.
            // It can break before its dots.
            add(site.replace(".", "\u200B."), 21f, R.color.popup_on_brand, bold = true).apply {
                contentDescription = site
                textDirection = View.TEXT_DIRECTION_LTR
                isAccessibilityHeading = true
            }
            if (account.isNotEmpty()) {
                add(context.getString(R.string.passkey_account), 13f, R.color.popup_on_brand_secondary, top = 10)
                add(account, 15f, R.color.popup_on_brand).apply {
                    maxLines = 2
                    ellipsize = TextUtils.TruncateAt.END
                }
            }
        }
        val list = column(R.color.popup_background).apply {
            add(context.getString(R.string.passkey_choose_database), 17f, R.color.popup_text, bold = true).apply {
                isAccessibilityHeading = true
            }
            vaults.forEach { vault ->
                addView(vaultButton(vault) {
                    setOnCancelListener(null)
                    dismiss()
                    choose(vault)
                }, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT).apply { topMargin = dp(8) })
            }
        }
        // Many vaults, large text or a phone on its side need more space.
        val page = SheetPage(context, dp(480)).apply {
            setBackgroundColor(context.getColor(R.color.popup_background))
            addView(LinearLayout(context).apply {
                orientation = LinearLayout.VERTICAL
                addView(header)
                addView(list)
            })
            clipToOutline = true
            outlineProvider = object : ViewOutlineProvider() {
                // Only the upper corners are round.
                override fun getOutline(view: View, outline: Outline) =
                    outline.setRoundRect(0, 0, view.width, view.height + dp(28), dp(28).toFloat())
            }
        }
        setContentView(FrameLayout(context).apply {
            addView(page, FrameLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT, Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL))
            // The sheet also fills the space behind the navigation bar.
            setOnApplyWindowInsetsListener { _, insets ->
                val bars = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout())
                setPadding(bars.left, bars.top + dp(24), bars.right, 0)
                list.setPadding(dp(24), dp(20), dp(24), dp(20) + bars.bottom)
                WindowInsets.CONSUMED
            }
            // Beside the sheet, like outside of any other dialog.
            setOnClickListener { cancel() }
            // TalkBack has the button to close it, and would read this as another one.
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
        })
        // Not visible. TalkBack says it when the sheet opens.
        setTitle(R.string.passkey_choose_database)
        window!!.apply {
            addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            decorView.importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
            decorView.importantForContentCapture = View.IMPORTANT_FOR_CONTENT_CAPTURE_NO_EXCLUDE_DESCENDANTS
            setDecorFitsSystemWindows(false)
            setLayout(MATCH_PARENT, MATCH_PARENT)
        }
        setOnCancelListener { activity.finish() }
    }

    private fun dp(value: Int) = context.dp(value)

    private fun column(color: Int) = LinearLayout(context).apply {
        orientation = LinearLayout.VERTICAL
        setBackgroundColor(context.getColor(color))
        setPadding(dp(24), dp(20), dp(24), dp(20))
    }

    private fun LinearLayout.add(text: String, size: Float, color: Int, bold: Boolean = false, top: Int = 0) =
        context.caption(text, size, color).also {
            if (bold) it.setTypeface(it.typeface, Typeface.BOLD)
            addView(it, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT).apply { topMargin = dp(top) })
        }

    private fun vaultButton(vault: PasskeyVault, choose: () -> Unit) =
        Button(context, null, android.R.attr.borderlessButtonStyle).apply {
            text = vault.name
            isAllCaps = false
            textSize = 16f
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(context.getColor(R.color.popup_on_container))
            gravity = Gravity.START or Gravity.CENTER_VERTICAL
            minHeight = dp(56)
            setPaddingRelative(dp(16), dp(12), dp(16), dp(12))
            background = RippleDrawable(
                ColorStateList.valueOf(context.getColor(R.color.popup_on_container) and 0x33FFFFFF),
                context.rounded(R.color.popup_container, 14), null)
            // Another app must not lie about what this button does.
            filterTouchesWhenObscured = true
            setOnClickListener { choose() }
        }
}

/** At most [maxWidth] wide, also after the phone was turned. The activity stays
 * then, and the sheet with it. */
private class SheetPage(context: Context, private val maxWidth: Int) : ScrollView(context) {
    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val width = minOf(MeasureSpec.getSize(widthMeasureSpec), maxWidth)
        super.onMeasure(MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY), heightMeasureSpec)
    }
}
