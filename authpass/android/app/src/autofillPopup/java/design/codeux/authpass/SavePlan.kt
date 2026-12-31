@file:Suppress("DEPRECATION")

package design.codeux.authpass

import android.app.assist.AssistStructure
import android.content.ComponentName
import android.content.Context
import android.os.Bundle
import android.os.Parcelable
import android.service.autofill.FillContext
import android.service.autofill.FillResponse
import android.service.autofill.SaveInfo
import android.service.autofill.SaveRequest
import android.view.autofill.AutofillId
import design.codeux.autofill_service.WebDomain

/** The fields of a login or a sign-up that somebody may type into. [repeated] is
 * the second field for a new password. */
internal data class SavePlan(
    val activity: ComponentName,
    val site: WebDomain?,
    val username: AutofillId?,
    val password: AutofillId,
    val repeated: AutofillId?,
) {
    /** Lets Android ask whether to save what gets typed. */
    fun addTo(response: FillResponse.Builder, earlier: SaveState? = null) {
        val type = SaveInfo.SAVE_DATA_TYPE_PASSWORD or
            if (username == null) 0 else SaveInfo.SAVE_DATA_TYPE_USERNAME
        val info = SaveInfo.Builder(type, arrayOf(password))
        val optional = listOfNotNull(username, repeated)
        if (optional.isNotEmpty()) info.setOptionalIds(optional.toTypedArray())
        // An app can hide its form without closing the screen. Browsers report a
        // submitted form themselves.
        if (site == null) info.setFlags(SaveInfo.FLAG_SAVE_ON_ALL_VIEWS_INVISIBLE)
        response.setSaveInfo(info.build())
        response.setClientState(SaveState(
            username = username, passwords = listOfNotNull(password, repeated),
            earlierUsername = earlier?.earlierUsername, attempt = earlier?.attempt,
        ).toBundle())
    }
}

/** What Android passes on from an answer to the request to save. Each answer
 * replaces the last one, so this must have everything. It comes back through the
 * app with the form, so it proves nothing. */
internal data class SaveState(
    val username: AutofillId? = null,
    val passwords: List<AutofillId> = emptyList(),
    /** Will stand for a login that AuthPass created for this form. */
    val created: String? = null,
    /** Only a hint. SplitLogins verifies the previous request again. */
    val earlierUsername: AutofillId? = null,
    val attempt: String? = null,
) {
    fun toBundle() = Bundle().apply {
        putInt("version", VERSION)
        putParcelable("username", username)
        putParcelableArrayList("passwords", ArrayList(passwords))
        putString("created", created)
        putParcelable("earlierUsername", earlierUsername)
        putString("attempt", attempt)
    }

    companion object {
        private const val VERSION = 1

        /** Empty for an unknown version, and without what can't be read. */
        fun of(bundle: Bundle?): SaveState = runCatching {
            if (bundle?.getInt("version") != VERSION) return SaveState()
            SaveState(
                bundle.id("username"),
                bundle.getParcelableArrayList<Parcelable>("passwords").orEmpty().map { it as AutofillId },
                bundle.getString("created"),
                bundle.id("earlierUsername"),
                bundle.getString("attempt"),
            )
        }.getOrDefault(SaveState())

        private fun Bundle.id(key: String) = getParcelable<Parcelable>(key) as AutofillId?
    }
}

internal sealed interface SaveInput

/** Why a request to save has no password that can be stored. */
internal enum class SaveProblem : SaveInput {
    /** The form isn't one that AuthPass asked to save. */
    UNCLEAR,
    EMPTY,

    /** Only bullets, which is all some browsers pass on. */
    HIDDEN,

    /** The two new passwords are not the same. */
    DIFFERENT,
}

/** Not a data class, so that nobody can log its contents by accident. */
internal class TypedLogin(
    val requester: String,
    val site: WebDomain?,
    /** Null if it is missing. */
    val username: String?,
    val password: String,
) : SaveInput

private const val BULLETS = "\u2022\u25CF\u2219"

/** The form that [state] belongs to. That isn't always the last one: Android also
 * passes on the forms after it which got no answer. */
private fun Context.savedForm(contexts: List<FillContext>, state: SaveState): Pair<FillContext, SavePlan>? {
    if (state.passwords.isEmpty()) return null
    return contexts.asReversed().firstNotNullOfOrNull { context ->
        popupForm(context.structure)?.savePlan()
            ?.takeIf { state.passwords.containsAll(listOfNotNull(it.password, it.repeated)) }
            ?.let { context to it }
    }
}

internal fun Context.savePlan(contexts: List<FillContext>, state: SaveState): SavePlan? =
    savedForm(contexts, state)?.second

/** Reads what was typed, and only from the fields of the [SavePlan]. The plan is
 * made again from the form itself. Only its fields which are also in the
 * [SaveState] count. This is the only place that reads values. */
internal fun Context.typedLogin(request: SaveRequest): SaveInput {
    val state = SaveState.of(request.clientState)
    val (context, plan) = savedForm(request.fillContexts, state) ?: return SaveProblem.UNCLEAR
    val passwords = listOfNotNull(plan.password, plan.repeated)
    // Android may copy the final value to every occurrence of an id. A
    // later screen (e.g. OTP) can reuse an id even without a recognized plan.
    val later = request.fillContexts.drop(request.fillContexts.indexOf(context) + 1)
    fun reused(id: AutofillId) = later.any { it.structure.containsField(id) }
    if (passwords.any(::reused)) return SaveProblem.UNCLEAR
    val username = plan.username?.takeIf { it == state.username && !reused(it) }
    val values = context.structure.values(passwords + listOfNotNull(username))
    val earlier = state.earlierUsername?.takeIf {
        plan.username == null && !context.structure.containsField(it) && !reused(it)
    }?.let { field ->
        (applicationContext as? PopupApplication)?.split?.previous(request.fillContexts, context, state)
            ?.structure?.values(listOf(field))?.get(field)
    }
    val password = values[plan.password].orEmpty()
    // Empty if the app cleared its form. Since Android 15 only the required field
    // keeps its text then.
    val repeated = plan.repeated?.let { values[it] }.orEmpty()
    return when {
        password.isEmpty() -> SaveProblem.EMPTY
        password.all { it in BULLETS } -> SaveProblem.HIDDEN
        repeated.isNotEmpty() && repeated != password -> SaveProblem.DIFFERENT
        else -> TypedLogin(
            plan.activity.packageName, plan.site,
            (values[username] ?: earlier?.takeUnless { it == password })?.takeIf { it.isNotBlank() }, password
        )
    }
}

private fun AssistStructure.containsField(id: AutofillId): Boolean {
    fun has(node: AssistStructure.ViewNode): Boolean =
        node.autofillId == id || (0 until node.childCount).any { has(node.getChildAt(it)) }
    return (0 until windowNodeCount).any { has(getWindowNodeAt(it).rootViewNode) }
}

private fun AssistStructure.values(ids: List<AutofillId>): Map<AutofillId, String> {
    val found = mutableMapOf<AutofillId, String>()
    fun visit(node: AssistStructure.ViewNode) {
        val id = node.autofillId
        if (id != null && id in ids) {
            node.autofillValue?.takeIf { it.isText }?.let { found[id] = it.textValue.toString() }
        }
        for (index in 0 until node.childCount) {
            visit(node.getChildAt(index))
        }
    }
    visit(getWindowNodeAt(0).rootViewNode)
    return found
}
