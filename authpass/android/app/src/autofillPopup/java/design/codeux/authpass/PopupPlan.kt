package design.codeux.authpass

import android.app.assist.AssistStructure
import android.content.ComponentName
import android.content.Context
import android.text.InputType
import android.view.View
import android.view.autofill.AutofillId
import design.codeux.autofill_service.WebDomain

/** The same field IDs govern display, authentication and the returned dataset.
 * It is either for a login or for a one-time code (TOTP), never for both. */
internal data class PopupPlan(
    val activity: ComponentName,
    val site: WebDomain?,
    val username: AutofillId?,
    val password: AutofillId?,
    val code: AutofillId? = null,
    val httpAuth: Boolean = false,
    /** The page that embeds the form, if that has another address than [site]. */
    val page: WebDomain? = null,
) {
    val fields get() = listOfNotNull(username, password, code)

    fun arguments(id: Int) = mapOf(
        "id" to id,
        "requester" to activity.packageName,
        "webDomains" to listOfNotNull(site?.toMap()),
        "page" to page?.toMap(),
        "trustedBrowser" to (site != null),
        "webTargetsCovered" to (site != null),
        "username" to (username != null),
        "usernameOnly" to (username != null && password == null),
        "code" to (code != null),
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

private val camelCaseBoundary = Regex("([a-z0-9])([A-Z])")
private fun String.splitCamelCase() = replace(camelCaseBoundary, "$1 $2")

private fun mentions(name: String, words: Set<String>, parts: List<String>): Boolean {
    val split = name.splitCamelCase().lowercase().split(Regex("[^a-z0-9]+"))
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

/** Only what the page itself says in autocomplete. Chromium has that as the hints.
 * Firefox has the attribute, and hints of its own: "password" for every masked
 * field, and "username" for its guess. */
private fun AssistStructure.ViewNode.purposes(): Set<String> =
    if (attribute("computed-autofill-hints") != null) hints()
    else attribute("autocomplete")?.lowercase()?.split(' ').orEmpty().toSet()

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

/** Who gets what is filled. It is an app if [site] is null. */
internal class PopupTarget(val site: WebDomain?, val page: WebDomain? = null)

/** Null if there is a website, but nobody can say for sure which one. [trusted]
 * says whether the app is a browser which may name a website. */
internal fun targetOf(activity: ComponentName, scope: WebScope, web: Boolean, trusted: Boolean): PopupTarget? {
    if (!web && scope.claims.isEmpty() && !BrowserSignatures.known(activity.packageName)) return PopupTarget(null)
    if (!trusted) return null
    if (!scope.coversAllTargets) return embeddedTarget(scope)
    return scope.claims.singleOrNull()?.takeIf { it.scheme == "https" }?.let { PopupTarget(it) }
}

/** A form that the page embeds from another address. Chromium gives the address of
 * the page to the form, and its own address to each field. All fields have to
 * belong to the same one. Only Dart has the public suffix list, so it decides
 * whether both are the same website. This leaves out what can't be.
 * AutoFill rule: embedded-forms (docs/autofill/rules.md) */
private fun embeddedTarget(scope: WebScope): PopupTarget? {
    val (page, site) = scope.targets.singleOrNull()?.takeIf { it.size == 2 } ?: return null
    if (scope.claims != setOf(page, site) || page.scheme != "https" || site.scheme != "https") return null
    fun end(host: WebDomain) = host.domain.lowercase().split('.').takeLast(2)
    return if (end(page) == end(site)) PopupTarget(site, page) else null
}

/** What a walk over a form found. The plans for filling and for saving are both
 * made from it, so that they can't disagree about its fields. */
internal class PopupForm(
    private val structure: AssistStructure,
    private val activity: ComponentName,
    private val scope: WebScope,
    private val web: Boolean,
    /** Whether the app is a browser which may name a website. */
    private val trusted: Boolean,
    private val usernames: List<AutofillId>,
    private val newUsernames: List<AutofillId>,
    private val passwords: List<AutofillId>,
    /** Without a hint for the current password, also those in [newPasswords]. */
    private val unmarkedPasswords: List<AutofillId>,
    private val newPasswords: List<AutofillId>,
    private val forms: List<List<String>>,
    private val fields: List<WebField>,
    /** Of every text field somebody can type into. */
    private val hints: Set<String>,
    private val webInputCount: Int,
    private val inferredUsername: Boolean,
    private val firstStep: AutofillId?,
    private val currentPassword: Boolean,
    private val ambiguous: Boolean,
    /** A field which claims two different purposes. */
    private val contradictory: Boolean,
    /** Whether the password can be a code, see [namesAPasscode]. */
    private val passcode: Boolean,
) {
    private fun target() = targetOf(activity, scope, web, trusted)

    fun fillPlan(): PopupPlan? {
        if (passwords.isEmpty() && unmarkedPasswords.isEmpty()) {
            val user = firstStep ?: return null
            // Some first pages (including Google) keep an invisible password
            // beside the only editable username. Never target that field.
            val inputs = fields.filter { it.type !in buttonTypes }
            val hiddenPassword = inputs.count { it.type == "password" } == 1 &&
                inputs.any { "username" in it.hints } &&
                inputs.none { "new-password" in it.hints || "new-username" in it.hints }
            if (ambiguous || forms.size > 1 || (inputs.size > 1 && !hiddenPassword) ||
                isForSomethingElse(forms, fields, hints) ||
                forms.flatten().any { mentions(it, otherFormWords, otherFormParts) }) return null
            val target = target() ?: return null
            // A native browser dialog cannot stand in for a web page.
            if ((target.site != null) != (webInputCount == 1)) return null
            return PopupPlan(activity, target.site, user, null, page = target.page)
        }
        val password = (passwords + unmarkedPasswords).singleOrNull() ?: return null
        val unmarked = unmarkedPasswords.isNotEmpty()
        if (unmarked && !unmarkedPasswordLogin(forms, fields)) return null
        // A single request can cover the entire form, even when focus starts
        // on a contact field. Only the two classified IDs get a presentation.
        if (ambiguous || usernames.size > 1 || password in usernames) return null
        if (passcode && structure.isPayment(password)) return null
        val target = target() ?: return null
        val site = target.site
        val username = if (!inferredUsername || (site != null && (currentPassword || unmarked) && webInputCount == 2)) {
            usernames.singleOrNull()
        } else null
        // A username search elsewhere on the page isn't part of this login.
        if (site != null && username != null && forms.isNotEmpty()) {
            val form = structure.formOf(listOf(username, password))
            if (form[username] !== form[password]) return PopupPlan(activity, site, null, password, page = target.page)
        }
        return PopupPlan(activity, site, username, password, page = target.page)
    }

    /** A login, or a sign-up if there is only a new password. */
    fun savePlan(): SavePlan? {
        val login = fillPlan() ?: return signUp()
        val password = login.password
        // AutoFill rule: embedded-forms (docs/autofill/rules.md)
        if (passcode || password == null || login.page != null) return null
        return SavePlan(login.activity, login.site, login.username, password, null)
    }

    private fun signUp(): SavePlan? {
        if (newPasswords.size !in 1..2 || passwords.isNotEmpty()) return null
        // A password without a hint can be the current one.
        if (unmarkedPasswords.size != newPasswords.size || contradictory) return null
        // A page can have several forms. One may only search for a username.
        val formOf = structure.formOf(usernames + newUsernames + newPasswords)
        val form = formOf[newPasswords[0]]
        if (newPasswords.any { formOf[it] !== form }) return null
        val names = (usernames + newUsernames).filter { formOf[it] === form }
        if (names.size > 1 || isForSomethingElse(forms, fields, hints)) return null
        val target = target() ?: return null
        // AutoFill rule: embedded-forms (docs/autofill/rules.md)
        if (target.page != null) return null
        val site = target.site
        // Only an app has this hint, so the website was not checked for it.
        if (site != null && newUsernames.isNotEmpty()) return null
        return SavePlan(activity, site, names.singleOrNull(), newPasswords[0], newPasswords.getOrNull(1))
    }
}

/** Whether the form of [password] asks for a card. A bank can ask for a card number
 * and a passcode to sign in, but then the page has to say that it is a login. What
 * the browser guesses doesn't count.
 * AutoFill rule: password-fields (docs/autofill/rules.md) */
private fun AssistStructure.isPayment(password: AutofillId): Boolean {
    val owner = formOf(listOf(password))[password]
    var card = false
    var login = false
    fun visit(node: AssistStructure.ViewNode) {
        // A field outside a form belongs only with other fields outside forms.
        if (node.htmlInfo?.tag == "form" && node !== owner) return
        if (node.htmlInfo?.tag == "input") {
            if (node.webField().isForACard()) card = true
            if (node.purposes().any { it == "username" || it == "current-password" }) login = true
        }
        for (index in 0 until node.childCount) {
            visit(node.getChildAt(index))
        }
    }
    visit(owner ?: getWindowNodeAt(0).rootViewNode)
    return card && !login
}

private fun AssistStructure.formOf(ids: List<AutofillId>): Map<AutofillId, AssistStructure.ViewNode?> {
    val found = mutableMapOf<AutofillId, AssistStructure.ViewNode?>()
    fun visit(node: AssistStructure.ViewNode, form: AssistStructure.ViewNode?) {
        val inside = if (node.htmlInfo?.tag == "form") node else form
        node.autofillId?.takeIf { it in ids }?.let { found[it] = inside }
        for (index in 0 until node.childCount) {
            visit(node.getChildAt(index), inside)
        }
    }
    visit(getWindowNodeAt(0).rootViewNode, null)
    return found
}

private val otherPurposes = listOf("one-time-code", "cc-", "creditcard")
private val codeParts = listOf(
    "onetime", "verificationcode", "confirmationcode", "securitycode", "smscode", "emailcode",
    "authcode", "logincode", "cardnumber"
)
private val cardWords = setOf("cvv", "cvc", "csc")
// A passcode with one of these is a code, not a password.
private val sentWords = setOf("sms", "mail", "email", "security")
private val sentParts = listOf("smspass", "mailpass", "securitypass", "verif")
private val codeLabels = listOf("onetime", "verificationcode", "confirmationcode", "securitycode")
private val changeWords = setOf("change", "reset", "recover", "recovery", "forgot")
private val changeParts = listOf("change", "reset", "update", "set", "edit", "forgot", "recover")
    .flatMap { listOf(it + "pass", it + "pw") }

/** A code or a card. Not "code" alone in a longer name, as in "postal code".
 * AutoFill rule: password-fields (docs/autofill/rules.md) */
private fun namesACode(name: String) = name.trim().equals("code", ignoreCase = true) ||
    mentions(name, codeWords + cardWords + "tan", codeParts)

/** Either a code or what a website calls its password. Good enough to fill it, but not
 * to save it. */
private fun namesAPasscode(name: String) = mentions(name, emptySet(), listOf("passcode"))

/** Whether a passcode is a code, going by all that describes the field. The words can
 * be apart, as in a field "passcode" with the placeholder "Sent via SMS". Without a
 * real label, Chromium takes the text around the field. There, a single "email" or
 * "security" can belong to something else.
 * AutoFill rule: password-fields (docs/autofill/rules.md) */
private fun WebField.isASentPasscode() = (names + label).any(::namesAPasscode) &&
    (names.any { mentions(it, sentWords, sentParts) } || mentions(label, codeWords + "sms", codeLabels + sentParts))

private fun WebField.isForACard() = names.any { mentions(it, cardWords, listOf("cardnumber")) } ||
    hints.any { it.startsWith("cc-") || it.startsWith("creditcard") } ||
    predictions.any { it.startsWith("CREDIT_CARD") }

private fun namesTheOldPassword(name: String) =
    mentions(name, setOf("current", "old"), listOf("currentpass", "oldpass", "existingpass"))

/** Whether a form with a new password also has a code or a card, or changes the
 * password of an account that exists. [fields] must include the hidden and
 * disabled ones, [hints] are those of all text fields. */
internal fun isForSomethingElse(forms: List<List<String>>, fields: List<WebField>, hints: Set<String>) =
    hints.any { hint -> "otp" in hint || otherPurposes.any { hint.startsWith(it) } } ||
        fields.any { "current-password" in it.hints } ||
        fields.any { it.type == "password" && it.names.any(::namesTheOldPassword) } ||
        fields.flatMap { it.predictions }.any { it == "ONE_TIME_CODE" || it.startsWith("CREDIT_CARD") } ||
        fields.flatMap { it.names }.any { namesACode(it) || namesAPasscode(it) } ||
        fields.any { mentions(it.label, codeWords, codeLabels) } ||
        forms.flatten().any { mentions(it, changeWords, changeParts) }

/** A lone email input can also be a subscription or a recovery form. Require
 * the page's username marker or a login-specific field name. Firefox supplies
 * its own guesses in autofillHints, so prefer the actual HTML attribute. */
private fun AssistStructure.ViewNode.firstUsername(input: Boolean, hints: Set<String>): Boolean {
    val names = if (input) names() else listOfNotNull(idEntry, hint)
    if (names.any { namesACode(it) || namesAPasscode(it) ||
            mentions(it, otherFormWords + setOf("search", "newsletter", "recover", "contact"), otherFormParts)
        }) return false
    if (input) {
        val field = webField()
        if (field.type !in loginTypes || !loginHints.containsAll(hints) ||
            field.predictions.any { it.startsWith("CREDIT_CARD") || it == "ONE_TIME_CODE" }) return false
        if ("username" in purposes()) return true
    } else {
        if (inputType and InputType.TYPE_MASK_CLASS != InputType.TYPE_CLASS_TEXT) return false
        if (hints == setOf("username")) return true
        if (hints.any { it !in setOf("emailaddress", "email") }) return false
    }
    return names.any { it.lowercase().replace(Regex("[ _-]"), "") in
        setOf("username", "login", "loginid", "loginemail", "loginfmt", "signinemail") }
}

/** Never inspect field contents, autofill values or extras. */
internal fun Context.popupForm(structure: AssistStructure): PopupForm? {
    val activity = structure.activityComponent ?: return null
    if (activity.packageName == packageName || structure.windowNodeCount != 1) return null
    val usernames = mutableListOf<AutofillId>()
    val newUsernames = mutableListOf<AutofillId>()
    val passwords = mutableListOf<AutofillId>()
    val unmarkedPasswords = mutableListOf<AutofillId>()
    val newPasswords = mutableListOf<AutofillId>()
    val forms = mutableListOf<List<String>>()
    val fields = mutableListOf<WebField>()
    val allHints = mutableSetOf<String>()
    var webInputCount = 0
    var textCount = 0
    var firstStep: AutofillId? = null
    var email: AutofillId? = null
    var accountAction = false
    var inferredUsername = false
    var currentPassword = false
    var ambiguous = false
    var contradictory = false
    var passcode = false
    var web = false
    val scope = inspectWebScope(
        roots = sequenceOf(structure.getWindowNodeAt(0).rootViewNode),
        children = { node -> (0 until node.childCount).asSequence().map(node::getChildAt) },
        website = { node ->
            if (node.htmlInfo != null || node.className == "android.webkit.WebView") web = true
            node.webDomain?.let { WebDomain(node.webScheme, it) }
        },
        isTarget = target@{ node ->
            // A native email field alone is ambiguous. A separate account
            // sign-in control on this screen provides the missing context.
            if (node.visibility == View.VISIBLE && node.isEnabled && node.idEntry == "btn_add_google_account") {
                accountAction = true
            }
            when (node.htmlInfo?.tag) {
                "form" -> forms.add(node.names())
                "input", "select", "textarea" -> fields.add(node.webField())
            }
            val id = node.autofillId ?: return@target false
            if (node.autofillType != View.AUTOFILL_TYPE_TEXT ||
                node.visibility != View.VISIBLE || !node.isEnabled) return@target false
            val hints = node.hints()
            allHints.addAll(hints)
            val input = node.htmlInfo?.tag == "input"
            if (input) webInputCount++
            val type = node.attribute("type")?.lowercase()
            val variation = node.inputType and InputType.TYPE_MASK_VARIATION
            val secret = (node.inputType and InputType.TYPE_MASK_CLASS == InputType.TYPE_CLASS_TEXT &&
                variation in passwordTypes) || type == "password"
            textCount++
            val first = textCount == 1 && !secret && node.firstUsername(input, hints)
            if (first) firstStep = id
            if (!input && !secret && node.idEntry == "auto_complete_input_email" &&
                hints.all { it in setOf("emailaddress", "email", "username") }) email = id
            val inferred = input && !secret && webUsernameCandidate(
                type, hints, node.names() + node.label(), node.attribute("computed-autofill-hints")
            )
            if (inferred) inferredUsername = true
            val user = "username" in hints || inferred
            val password = "password" in hints || "current-password" in hints
            val newPassword = "new-password" in hints || "newpassword" in hints
            val newUsername = "newusername" in hints
            if (input && "current-password" in hints) currentPassword = true
            // A masked code or card number isn't a login password. Check this
            // input only, since a login may also have a separate code field.
            if (input && secret) {
                val field = fields.last()
                if (field.names.any(::namesAPasscode)) passcode = true
                if (field.names.any(::namesACode) || field.isASentPasscode() ||
                    field.predictions.any { it == "ONE_TIME_CODE" || it.startsWith("CREDIT_CARD") }) {
                    ambiguous = true
                }
            }
            if (newPassword || newUsername ||
                (secret && !password && !input) || (password && !secret) || (user && (password || secret))) {
                ambiguous = true
            }
            if (newPassword && (!secret || user || newUsername)) contradictory = true
            if (newUsername && !user) newUsernames.add(id)
            if (secret && !password) {
                unmarkedPasswords.add(id)
                if (newPassword) newPasswords.add(id)
                return@target true
            }
            if (!password && !user) return@target first
            if (hints.any { hint -> "otp" in hint || otherPurposes.any { hint.startsWith(it) } }) ambiguous = true
            if (user) usernames.add(id) else passwords.add(id)
            true
        }
    )
    return PopupForm(
        structure, activity, scope, web, BrowserSignatures.trusted(this, activity.packageName),
        usernames, newUsernames, passwords, unmarkedPasswords, newPasswords, forms, fields, allHints, webInputCount, inferredUsername,
        (firstStep ?: email.takeIf { accountAction && !web }).takeIf { textCount == 1 },
        currentPassword, ambiguous, contradictory, passcode,
    )
}

// Flutter and React Native mark every field for a code as one for a text message.
private val codeHints = setOf("one-time-code", "smsotpcode", "2faappotpcode")
private val codeFieldParts = listOf("onetime") + listOf(
    "verification", "confirmation", "authenticator", "authentication", "auth", "login", "security",
    "sms", "email", "twofactor"
).map { it + "code" }
private val codeTypes = setOf(null, "", "text", "tel", "number")
// "Card security code" is the number on the back of a card. The browser has most of these names.
private val cardCodeParts = listOf("cardnumber", "creditcard", "cardverification", "cardsecurity", "cvv")
// A label can include nearby text like "Country code (CC)". Only a field name
// can rule out a code on the strength of "cc" alone.
private val cardLabelWords = (cardWords + setOf("ccv", "cvn")).flatMap { listOf(it, it + "2") }.toSet()
private val cardCodeWords = cardLabelWords + "cc"
private val acronymBoundary = Regex("([A-Z])([A-Z][a-z])")
// A word boundary distinguishes billingCCsecurityCode from ACCsecurityCode.
private val joinedCardCode = Regex(
    "(?:^|[^a-z])(?:cc|cvc|csc|ccv|cvn)[^a-z]*(?:security|verification)", RegexOption.IGNORE_CASE
)

// Split CVCVerificationCode for the card check without accepting new OTP hints.
private fun namesACardCode(text: String, words: Set<String>) =
    joinedCardCode.containsMatchIn(text.splitCamelCase()) ||
        mentions(text.replace(acronymBoundary, "$1 $2"), words, cardCodeParts)

/** Whether a field says that it is for a one-time code. A short field for numbers
 * isn't enough. [names] never include the label, because without a real one,
 * Chromium takes the text around the field. A card label can still rule out a code.
 * AutoFill rule: code-fields (docs/autofill/rules.md) */
internal fun isForACode(field: WebField, purposes: Set<String>, names: List<String>): Boolean {
    if (field.type !in codeTypes || field.isForACard()) return false
    // For an app, only these have the id of the field.
    if (names.any { namesACardCode(it, cardCodeWords) } || namesACardCode(field.label, cardLabelWords)) return false
    val stated = purposes.filterNot { it in noPurpose || it.startsWith("section-") }
    if (stated.isNotEmpty()) return codeHints.containsAll(stated)
    return names.any { mentions(it, codeWords + "tan", codeFieldParts) }
}

/** The single field for a one-time code. Not if its form has other fields that
 * somebody types into: those can be boxes for one digit each, and a code must
 * never get into only one of them. Android hides the suggestions once there is
 * something in the field.
 * AutoFill rule: code-fields (docs/autofill/rules.md) */
internal fun Context.codePlan(structure: AssistStructure): PopupPlan? {
    val activity = structure.activityComponent ?: return null
    if (activity.packageName == packageName || structure.windowNodeCount != 1) return null
    val codes = mutableListOf<AutofillId>()
    val appFields = mutableListOf<AutofillId>()
    val webFields = mutableListOf<AutofillId>()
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
            if (node.autofillType != View.AUTOFILL_TYPE_TEXT || node.visibility != View.VISIBLE) return@target false
            // Some pages only enable the next box after a digit.
            if (!node.isEnabled && node.maxTextLength != 1) return@target false
            val html = node.htmlInfo != null
            (if (html) webFields else appFields).add(id)
            val variation = node.inputType and InputType.TYPE_MASK_VARIATION
            // An app can also mask a field for numbers, as for a PIN.
            val masked = when (node.inputType and InputType.TYPE_MASK_CLASS) {
                InputType.TYPE_CLASS_TEXT -> variation in passwordTypes
                InputType.TYPE_CLASS_NUMBER -> variation == InputType.TYPE_NUMBER_VARIATION_PASSWORD
                else -> false
            }
            // Too short for a code, or a box for one digit. Unknown is 0 or less.
            if (!node.isEnabled || masked || node.maxTextLength in 1..5) return@target false
            val purposes = if (html) node.purposes() else node.hints()
            val names = if (html) node.names() else node.names() + listOfNotNull(node.idEntry)
            isForACode(node.webField(), purposes, names).also { if (it) codes.add(id) }
        }
    )
    val code = codes.singleOrNull() ?: return null
    val target = targetOf(activity, scope, web, BrowserSignatures.trusted(this, activity.packageName)) ?: return null
    val site = target.site
    // The address bar of a browser isn't part of the page.
    val others = if (site != null) webFields else appFields + webFields
    val form = structure.formOf(others)
    if (code !in others || others.any { it != code && form[it] === form[code] }) return null
    return PopupPlan(activity, site, null, null, code, page = target.page)
}

/** The plans for a login and for a code. A page can have both, and each is only
 * offered at its own fields. */
internal fun Context.popupPlans(structure: AssistStructure, form: PopupForm? = popupForm(structure)) = listOfNotNull(
    runCatching { form?.fillPlan() ?: chromeHttpAuth(structure) }.getOrNull(),
    runCatching { codePlan(structure) }.getOrNull(),
)

/** The plan which somebody needs at the field [focused], otherwise the login. */
internal fun Context.popupPlan(
    structure: AssistStructure,
    focused: AutofillId? = null,
    form: PopupForm? = popupForm(structure),
): PopupPlan? = popupPlans(structure, form).let { plans ->
    plans.firstOrNull { focused != null && focused == it.code } ?: plans.firstOrNull()
}

/**
 * Chrome's LoginPrompt has two native EditTexts. AlertDialogEditText puts the
 * challenger's URL on each one. The tab behind the dialog may be a separate
 * window. Never take a field or an address from it. Only offer filling here.
 * AutoFill rule: password-fields (docs/autofill/rules.md)
 */
private fun Context.chromeHttpAuth(structure: AssistStructure): PopupPlan? {
    val activity = structure.activityComponent ?: return null
    val chrome = "com.android.chrome"
    if (activity.packageName != chrome || structure.windowNodeCount !in 1..2) return null
    val dialog = structure.windowNodeCount - 1
    val fields = mutableListOf<AssistStructure.ViewNode>()
    fun check(node: AssistStructure.ViewNode, inDialog: Boolean): Boolean {
        if (node.htmlInfo != null || node.className == "android.webkit.WebView") return false
        if (node.autofillType == View.AUTOFILL_TYPE_TEXT) {
            if (!inDialog || fields.size == 2 || !node.isEnabled || node.visibility != View.VISIBLE) return false
            if (node.className != "android.widget.EditText" || node.idPackage != chrome) return false
            fields.add(node)
        } else if (node.webDomain != null) return false
        return (0 until node.childCount).all { check(node.getChildAt(it), inDialog) }
    }
    for (index in 0..dialog) {
        if (!check(structure.getWindowNodeAt(index).rootViewNode, index == dialog)) return null
    }
    if (fields.size != 2) return null
    val (user, secret) = fields
    if (user.idEntry != "username" || secret.idEntry != "password") return null
    if (user.inputType != (InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS) ||
        secret.inputType != (InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD)) return null
    // Android 17 adds passwordAuto even though Chrome sets no hints.
    if (user.hints().isNotEmpty() || secret.hints().any { it != "passwordauto" }) return null
    val domain = user.webDomain?.takeIf { it.isNotBlank() } ?: return null
    if (secret.webDomain != domain || user.webScheme != "https" || secret.webScheme != "https") return null
    val username = user.autofillId ?: return null
    val password = secret.autofillId ?: return null
    if (username == password || !BrowserSignatures.trusted(this, chrome)) return null
    return PopupPlan(activity, WebDomain("https", domain), username, password, httpAuth = true)
}
