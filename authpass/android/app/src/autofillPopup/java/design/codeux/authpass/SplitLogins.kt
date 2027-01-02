package design.codeux.authpass

import android.os.SystemClock
import android.service.autofill.FillContext
import java.util.UUID

/** Process-local, single-use suggestions. Neither hash is a credential or a
 * permission. An unrelated tab may have the same browser and site. */
internal class NextLogin(val login: String, val account: String, val linked: Boolean)

/** Keep only the most recent attempt. Do not retain AssistStructures or values. */
internal class SplitLogins(
    private val app: PopupApplication,
    private val now: () -> Long = SystemClock::elapsedRealtime,
) {
    private class Start(
        val plan: PopupPlan, val request: Int, var signer: String?, val time: Long, val save: Boolean,
    ) {
        val token = UUID.randomUUID().toString()
        var choice: NextLogin? = null
        var passwordRequest: Int? = null
    }

    private var start: Start? = null

    fun clear() { start = null }

    private fun signer(plan: PopupPlan): String? =
        // A web target already passed BrowserSignatures and HTTPS checks.
        if (plan.site != null) plan.activity.packageName else app.permissions.signer(plan.activity.packageName)

    private fun active(plan: PopupPlan): Start? = start?.takeIf {
        now() - it.time in 0 until 300_000L &&
            it.plan.activity.packageName == plan.activity.packageName && it.plan.site == plan.site &&
            it.plan.page == plan.page && it.signer != null && signer(plan) == it.signer
    }

    /** A second page can be a new session. In that case the user may still
     * select the same account, but consent and typed values don't cross over. */
    fun begin(plan: PopupPlan, contexts: List<FillContext>, save: Boolean): NextLogin? {
        // A one-time code is independent, even when it follows the password.
        // Keep the save state, but never offer the previous account here.
        if (plan.code != null) {
            start?.choice = null
            return null
        }
        if (plan.username != null) {
            clear()
            if (plan.password == null) {
                start = Start(plan, contexts.last().requestId, signer(plan), now(), save)
            }
            return null
        }
        val first = active(plan)
        if (first == null) {
            clear()
            return null
        }
        val previous = first.choice ?: return null
        return NextLogin(previous.login, previous.account, first.matches(contexts.getOrNull(contexts.size - 2)))
            .also { first.choice = it }
    }

    fun valid(plan: PopupPlan, choice: NextLogin) = active(plan)?.choice === choice

    fun filled(plan: PopupPlan, values: Map<*, *>?) {
        if (plan.password != null) {
            start?.choice = null
            return
        }
        // Android may only make the requesting app visible after a user tap.
        // Bind it here only for the original offer, never on a later page.
        val first = start?.takeIf { it.plan === plan } ?: return
        if (first.signer == null) first.signer = signer(plan)
        if (active(plan) !== first) return
        val login = values?.get("login") as? String ?: return
        val account = values["account"] as? String ?: return
        first.choice = NextLogin(login, account, false)
    }

    private fun Start.matches(context: FillContext?): Boolean =
        context != null && request == context.requestId &&
            runCatching { app.popupForm(context.structure)?.fillPlan() == plan }.getOrDefault(false)

    fun earlier(plan: PopupPlan, contexts: List<FillContext>): SaveState? {
        if (plan.username != null || plan.password == null || plan.httpAuth) return null
        val first = active(plan) ?: return null
        // Android can propagate a reused id's final value to *both* screens.
        if (!first.save || first.plan.username == plan.password ||
            !first.matches(contexts.getOrNull(contexts.size - 2))) return null
        first.passwordRequest = contexts.last().requestId
        return SaveState(earlierUsername = first.plan.username, attempt = first.token)
    }

    /** Recheck both forms on save. A client bundle, or a recycled field id,
     * cannot identify an earlier account on its own. */
    fun previous(contexts: List<FillContext>, password: FillContext, state: SaveState): FillContext? {
        val plan = app.popupForm(password.structure)?.fillPlan() ?: return null
        val first = active(plan) ?: return null
        if (plan.username != null || first.plan.username == plan.password ||
            !first.save || first.token != state.attempt ||
            first.passwordRequest != password.requestId || first.plan.username != state.earlierUsername) return null
        val previous = contexts.getOrNull(contexts.indexOf(password) - 1)
        return previous?.takeIf { first.matches(it) }
    }
}
