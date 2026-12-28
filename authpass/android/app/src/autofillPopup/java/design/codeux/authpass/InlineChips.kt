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

/** The title, and the masked username or the number that Dart adds to equal rows. */
internal fun chipText(label: String): Pair<String, String?> {
    val split = label.lastIndexOf(" · ")
    if (split > 0) return label.take(split) to label.substring(split + 3)
    val (title, number) = numbered.matchEntire(label)?.destructured ?: return label to null
    return title to number
}

private const val TITLE_LENGTH = 24

/**
 * What the chips for [labels] show. Android gives the title all the space it
 * wants, and what doesn't fit after it is gone. So a long title loses its middle.
 * Its start and end differ more often, for example in addresses.
 */
internal fun chipTexts(labels: List<String>): List<Pair<String, String?>> {
    val full = labels.map(::chipText)
    val short = full.map { (title, end) -> (if (end == null) title else shorten(title)) to end }
    // Different titles must not look the same because of this, even if something else
    // follows. That is what doesn't fit in a narrow keyboard.
    return if (titles(short) < titles(full)) full else short
}

private fun titles(texts: List<Pair<String, String?>>) = texts.distinctBy { it.first }.size

private fun shorten(title: String): String {
    if (title.codePointCount(0, title.length) <= TITLE_LENGTH) return title
    val half = TITLE_LENGTH / 2
    return title.substring(0, title.offsetByCodePoints(0, half)).trimEnd() + "…" +
        title.substring(title.offsetByCodePoints(title.length, 1 - half)).trimStart()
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
    val texts = chipTexts(shown.map { rows[it].label })
    return shown.indices.associate { shown[it] to chip(rows[shown[it]], texts[it], used[it], attribution) }
}

// The slice is what InlinePresentation takes. The library only hides its getter.
@SuppressLint("RestrictedApi")
private fun Context.chip(
    row: PopupRow,
    text: Pair<String, String?>,
    spec: InlinePresentationSpec,
    attribution: PendingIntent,
): InlinePresentation {
    val (title, subtitle) = text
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
