package design.codeux.authpass

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.Context
import android.graphics.BlendMode
import android.graphics.drawable.Icon
import android.service.autofill.InlinePresentation
import android.view.inputmethod.InlineSuggestionsRequest
import android.widget.inline.InlinePresentationSpec
import androidx.autofill.inline.UiVersions
import androidx.autofill.inline.v1.InlineSuggestionUi

/**
 * The rows a keyboard with room for [max] suggestions gets, by index. The last
 * row is Search or Unlock. It stays, because the other accounts are behind it.
 */
internal fun inlineRows(count: Int, max: Int): List<Int> = when {
    count <= 0 || max <= 0 -> emptyList()
    count <= max -> (0 until count).toList()
    else -> (0 until max - 1).toList() + (count - 1)
}

private val numbered = Regex("""(.+) (\(\d+\))""")

/**
 * A chip is narrow. Give the masked username its own text, so that a long title
 * can't push it out and make two accounts look the same. Without a username, the
 * number that Dart adds to equal rows gets it.
 */
internal fun chipText(label: String): Pair<String, String?> {
    val split = label.lastIndexOf(" · ")
    if (split > 0) return label.take(split) to label.substring(split + 3)
    val (title, number) = numbered.matchEntire(label)?.destructured ?: return label to null
    return title to number
}

/**
 * The rows as suggestions in the keyboard, by row index. Empty if the keyboard
 * can't show them. Android then uses the dropdown, which it also does if none of
 * the rows has a chip. It never shows both, so there are no partial results.
 *
 * Android draws the chips. The keyboard can't read them.
 */
internal fun Context.inlineChips(
    rows: List<PopupRow>,
    request: InlineSuggestionsRequest?,
): Map<Int, InlinePresentation> {
    val specs = request?.inlinePresentationSpecs.orEmpty()
    if (request == null || specs.isEmpty()) return emptyMap()
    // Android wants to know what a long press opens.
    val launch = packageManager.getLaunchIntentForPackage(packageName) ?: return emptyMap()
    val attribution = PendingIntent.getActivity(this, 0, launch, PendingIntent.FLAG_IMMUTABLE)
    val shown = inlineRows(rows.size, request.maxSuggestionCount)
    // The last spec is for all further suggestions.
    val used = shown.indices.map { specs[minOf(it, specs.lastIndex)] }
    if (used.any { UiVersions.INLINE_UI_VERSION_1 !in UiVersions.getVersions(it.style) }) return emptyMap()
    return shown.zip(used) { index, spec -> index to chip(rows[index], spec, attribution) }.toMap()
}

// The slice is what InlinePresentation takes. The library only hides its getter.
@SuppressLint("RestrictedApi")
private fun Context.chip(row: PopupRow, spec: InlinePresentationSpec, attribution: PendingIntent): InlinePresentation {
    val (title, subtitle) = chipText(row.label)
    val icon = Icon.createWithResource(this, row.icon)
    // The keyboard may color the symbols, but not the logo.
    if (row.icon == R.drawable.ic_logo) icon.setTintBlendMode(BlendMode.DST)
    val content = InlineSuggestionUi.newContentBuilder(attribution)
        .setTitle(title)
        .setStartIcon(icon)
        .setContentDescription(listOfNotNull(row.label, row.detail).joinToString(", "))
    if (subtitle != null) content.setSubtitle(subtitle)
    return InlinePresentation(content.build().slice, spec, false)
}
