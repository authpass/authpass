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

    /** Whether a login with these [addresses] is saved for exactly the website
     * that asks. Dart decides the same. Always false for an app. */
    fun isSavedIn(addresses: Any?): Boolean {
        if (site == null || !site.scheme.equals("https", ignoreCase = true)) return false
        return "https://${site.domain.lowercase()}" in (addresses as? List<*>).orEmpty()
    }
}

private val passwordTypes = setOf(
    InputType.TYPE_TEXT_VARIATION_PASSWORD, InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD
)

/** A name is weaker than autocomplete. Only consider an otherwise unclassified
 * text input beside the only password in a web login. [names] are its name, id,
 * label and placeholder. The caller must include it in document coverage and
 * verify the browser. */
internal fun webUsernameCandidate(
    type: String?,
    hints: Set<String>,
    names: List<String>,
    prediction: String?
): Boolean {
    if (type != null && type != "text") return false
    if (!noPurpose.containsAll(hints)) return false
    return when (prediction) {
        "USERNAME", "USERNAME_AND_EMAIL_ADDRESS" -> true
        null, "", "UNKNOWN_TYPE", "NO_SERVER_DATA" ->
            names.any { it.trim().equals("username", ignoreCase = true) }
        else -> false
    }
}

/** How a page and its browser describe a form field. Never its contents.
 * [names] are its name, id and placeholder. */
internal data class WebField(
    val type: String?,
    val hints: Set<String> = emptySet(),
    val names: List<String> = emptyList(),
    val label: String = "",
    val predictions: Set<String> = emptySet()
)

// autocomplete="off" and "on" say nothing about what a field is for.
private val noPurpose = setOf("", "on", "off")
private val loginHints = noPurpose + setOf("username", "email", "tel", "webauthn")
private val loginTypes = setOf(null, "", "text", "email", "tel")
private val buttonTypes = setOf("hidden", "checkbox", "submit", "button", "image", "reset")
private val passwordPredictions = setOf(
    "", "UNKNOWN_TYPE", "NO_SERVER_DATA", "PASSWORD", "NOT_NEW_PASSWORD", "NOT_ACCOUNT_CREATION_PASSWORD"
)

private val codeWords = setOf("otp", "totp", "mfa", "2fa")
private val otherFormWords = codeWords + setOf("token", "again", "change", "reset", "create")
private val otherFormParts = listOf(
    "signup", "register", "registr", "createaccount", "newpass", "newpw", "passwordnew", "changepass",
    "resetpass", "confirm", "verif", "repeat", "retype", "reenter", "onetime"
)

// Without a real label, Chromium takes the text around the field. In a login
// that includes links such as "Register", "Reset password" or "Sign in with a code".
private val labelParts = listOf(
    "newpass", "createpass", "createapass", "chooseapass", "confirmpass", "confirmnew",
    "repeatpass", "retypepass", "reenterpass", "onetime", "verificationcode", "securitycode"
)

private fun mentions(name: String, words: Set<String>, parts: List<String>): Boolean {
    val split = name.replace(Regex("([a-z0-9])([A-Z])"), "$1 $2").lowercase()
        .split(Regex("[^a-z0-9]+"))
    val joined = split.joinToString("")
    return split.any { it in words } || parts.any { it in joined }
}

/** Chromium passes on a password input without autocomplete as it is. Accept
 * it only as the single password of a form with at most one other field, and
 * only if nothing says that the form does something other than sign in.
 * [fields] must include the hidden and disabled ones. */
internal fun unmarkedPasswordLogin(forms: List<List<String>>, fields: List<WebField>): Boolean {
    if (forms.size > 1) return false
    val inputs = fields.filter { it.type !in buttonTypes }
    val password = inputs.singleOrNull { it.type == "password" } ?: return false
    if (inputs.size > 2) return false
    if (!noPurpose.containsAll(password.hints)) return false
    if (!passwordPredictions.containsAll(password.predictions)) return false
    val other = inputs.firstOrNull { it !== password }
    if (other != null) {
        if (other.type !in loginTypes || !loginHints.containsAll(other.hints)) return false
        if (other.predictions.any { it == "ONE_TIME_CODE" || it.startsWith("CREDIT_CARD") }) return false
    }
    // Ruby on Rails calls its sign-in form new_user, so "new" counts only in fields.
    return forms.flatten().none { mentions(it, otherFormWords, otherFormParts) } &&
        inputs.flatMap { it.names }.none { mentions(it, otherFormWords + setOf("new", "code"), otherFormParts) } &&
        inputs.none { mentions(it.label, codeWords, labelParts) }
}

private fun AssistStructure.ViewNode.attribute(key: String) =
    htmlInfo?.attributes?.firstOrNull { it.first == key }?.second

private fun AssistStructure.ViewNode.hints() =
    autofillHints.orEmpty().map { it.lowercase() }.toSet() +
        attribute("autocomplete")?.lowercase()?.split(' ').orEmpty()

private fun AssistStructure.ViewNode.names() = listOfNotNull(
    attribute("name"), attribute("id"), attribute("placeholder") ?: hint
)

private fun AssistStructure.ViewNode.label() = attribute("label").orEmpty()

private fun AssistStructure.ViewNode.webField() = WebField(
    // A select has no type in Firefox.
    attribute("type")?.lowercase() ?: htmlInfo?.tag?.takeIf { it != "input" },
    hints(),
    names(),
    label(),
    listOf(
        "computed-autofill-hints", "ua-autofill-hints", "crowdsourcing-autofill-hints",
        "crowdsourcing-predictions-autofill-hints"
    ).flatMap { attribute(it).orEmpty().split(',') }.toSet()
)

/** Never inspect field contents, autofill values or extras. */
internal fun Context.popupPlan(structure: AssistStructure): PopupPlan? {
    val activity = structure.activityComponent ?: return null
    if (activity.packageName == packageName || structure.windowNodeCount != 1) return null
    val usernames = mutableListOf<AutofillId>()
    val passwords = mutableListOf<AutofillId>()
    val unmarkedPasswords = mutableListOf<AutofillId>()
    val forms = mutableListOf<List<String>>()
    val fields = mutableListOf<WebField>()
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
            when (node.htmlInfo?.tag) {
                "form" -> forms.add(node.names())
                "input", "select", "textarea" -> fields.add(node.webField())
            }
            val id = node.autofillId ?: return@target false
            if (node.autofillType != View.AUTOFILL_TYPE_TEXT ||
                node.visibility != View.VISIBLE || !node.isEnabled) return@target false
            val hints = node.hints()
            val input = node.htmlInfo?.tag == "input"
            if (input) webInputCount++
            val type = node.attribute("type")?.lowercase()
            val variation = node.inputType and InputType.TYPE_MASK_VARIATION
            val secret = (node.inputType and InputType.TYPE_MASK_CLASS == InputType.TYPE_CLASS_TEXT &&
                variation in passwordTypes) || type == "password"
            val inferred = input && !secret && webUsernameCandidate(
                type, hints, node.names() + node.label(), node.attribute("computed-autofill-hints")
            )
            if (inferred) inferredUsername = true
            val user = "username" in hints || inferred
            val password = "password" in hints || "current-password" in hints
            if (input && "current-password" in hints) currentPassword = true
            if ("new-password" in hints || "newpassword" in hints || "newusername" in hints ||
                (secret && !password && !input) || (password && !secret) || (user && (password || secret))) {
                ambiguous = true
            }
            if (secret && !password) {
                unmarkedPasswords.add(id)
                return@target true
            }
            if (!password && !user) return@target false
            if (hints.any { it.contains("otp") || it == "one-time-code" }) ambiguous = true
            if (user) usernames.add(id) else passwords.add(id)
            true
        }
    )
    val password = (passwords + unmarkedPasswords).singleOrNull() ?: return null
    val unmarked = unmarkedPasswords.isNotEmpty()
    if (unmarked && !unmarkedPasswordLogin(forms, fields)) return null
    // A single request can cover the entire form, even when focus starts
    // on a contact field. Only the two classified IDs get a presentation.
    if (ambiguous || usernames.size > 1 || password in usernames) return null
    val site = if (web || scope.claims.isNotEmpty() || BrowserSignatures.known(activity.packageName)) {
        if (!scope.coversAllTargets || !BrowserSignatures.trusted(this, activity.packageName)) return null
        scope.claims.singleOrNull()?.takeIf { it.scheme == "https" } ?: return null
    } else null
    val username = if (!inferredUsername || (site != null && (currentPassword || unmarked) && webInputCount == 2)) {
        usernames.singleOrNull()
    } else null
    return PopupPlan(activity, site, username, password)
}
