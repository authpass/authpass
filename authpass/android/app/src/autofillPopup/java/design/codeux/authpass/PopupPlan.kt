package design.codeux.authpass

import android.app.assist.AssistStructure
import android.content.ComponentName
import android.content.Context
import android.text.InputType
import android.view.View
import android.view.autofill.AutofillId
import design.codeux.autofill_service.WebDomain

/** The same field IDs govern display, authentication and the returned dataset. */
internal data class PopupPlan(
    val activity: ComponentName,
    val site: WebDomain?,
    val username: AutofillId?,
    val password: AutofillId
) {
    fun arguments(id: Int) = mapOf(
        "id" to id,
        "requester" to activity.packageName,
        "webDomains" to listOfNotNull(site?.toMap()),
        "trustedBrowser" to (site != null),
        "webTargetsCovered" to (site != null),
        "username" to (username != null)
    )
}

private val passwordTypes = setOf(
    InputType.TYPE_TEXT_VARIATION_PASSWORD, InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD
)

/** A placeholder is weaker than autocomplete. Only consider an otherwise
 * unclassified text input beside an explicit current-password in a web login.
 * The caller must include it in document coverage and verify the browser. */
internal fun webUsernameCandidate(
    type: String?,
    hints: Set<String>,
    placeholder: String?,
    prediction: String?
): Boolean {
    if (type != null && type != "text") return false
    if (hints.any { it.isNotBlank() }) return false
    return when (prediction) {
        "USERNAME", "USERNAME_AND_EMAIL_ADDRESS" -> true
        null, "", "UNKNOWN_TYPE", "NO_SERVER_DATA" -> placeholder.equals("username", ignoreCase = true)
        else -> false
    }
}

/** Never inspect field contents, autofill values or extras. */
internal fun Context.popupPlan(structure: AssistStructure): PopupPlan? {
    val activity = structure.activityComponent ?: return null
    if (activity.packageName == packageName || structure.windowNodeCount != 1) return null
    val usernames = mutableListOf<AutofillId>()
    val passwords = mutableListOf<AutofillId>()
    var webInputCount = 0
    var inferredUsername = false
    var currentPassword = false
    var ambiguous = false
    var web = false
    val scope = inspectWebScope(
        roots = sequenceOf(structure.getWindowNodeAt(0).rootViewNode),
        children = { node -> (0 until node.childCount).asSequence().map(node::getChildAt) },
        website = { node ->
            if (node.htmlInfo != null || node.className == "android.webkit.WebView") web = true
            node.webDomain?.let { WebDomain(node.webScheme, it) }
        },
        isTarget = target@{ node ->
            val id = node.autofillId ?: return@target false
            if (node.autofillType != View.AUTOFILL_TYPE_TEXT ||
                node.visibility != View.VISIBLE || !node.isEnabled) return@target false
            val hints = node.autofillHints.orEmpty().map { it.lowercase() }.toMutableSet()
            val html = node.htmlInfo?.attributes.orEmpty()
            fun attribute(key: String) = html.firstOrNull { it.first == key }?.second
            attribute("autocomplete")?.lowercase()?.split(' ')?.let { hints.addAll(it) }
            val input = node.htmlInfo?.tag == "input"
            if (input) webInputCount++
            val type = attribute("type")?.lowercase()
            val variation = node.inputType and InputType.TYPE_MASK_VARIATION
            val secret = (node.inputType and InputType.TYPE_MASK_CLASS == InputType.TYPE_CLASS_TEXT &&
                variation in passwordTypes) || type == "password"
            val inferred = input && !secret && webUsernameCandidate(
                type, hints, attribute("placeholder") ?: node.hint, attribute("computed-autofill-hints")
            )
            if (inferred) inferredUsername = true
            val user = "username" in hints || inferred
            val password = "password" in hints || "current-password" in hints
            if (input && "current-password" in hints) currentPassword = true
            if ("new-password" in hints || "newpassword" in hints || "newusername" in hints ||
                (secret && !password) || (password && !secret) || (user && password)) {
                ambiguous = true
            }
            if (!password && !user) return@target false
            if (hints.any { it.contains("otp") || it == "one-time-code" }) ambiguous = true
            if (user) usernames.add(id) else passwords.add(id)
            true
        }
    )
    val password = passwords.singleOrNull() ?: return null
    // A single request can cover the entire form, even when focus starts
    // on a contact field. Only the two classified IDs get a presentation.
    if (ambiguous || usernames.size > 1 || password in usernames) return null
    val site = if (web || scope.claims.isNotEmpty() || BrowserSignatures.known(activity.packageName)) {
        if (!scope.coversAllTargets || !BrowserSignatures.trusted(this, activity.packageName)) return null
        scope.claims.singleOrNull()?.takeIf { it.scheme == "https" } ?: return null
    } else null
    val username = if (!inferredUsername || (site != null && currentPassword && webInputCount == 2)) {
        usernames.singleOrNull()
    } else null
    return PopupPlan(activity, site, username, password)
}
