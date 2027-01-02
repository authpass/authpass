@file:Suppress("DEPRECATION")

package design.codeux.authpass

import android.app.PendingIntent
import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import android.net.Uri
import android.os.CancellationSignal
import android.os.SystemClock
import android.service.autofill.Dataset
import android.service.autofill.FillCallback
import android.service.autofill.FillRequest
import android.service.autofill.FillResponse
import android.service.autofill.InlinePresentation
import android.service.autofill.SaveCallback
import android.service.autofill.SaveInfo
import android.service.autofill.SaveRequest
import android.util.Log
import android.view.View
import android.view.inputmethod.InlineSuggestionsRequest
import android.widget.RemoteViews
import design.codeux.autofill_service.AutofillDelegate

private const val WARM_BUDGET_MS = 300L
private const val IDLE_BUDGET_MS = 1_500L
private const val IDLE_INTERVAL_MS = 30_000L
private const val KEYGUARD_BUDGET_MS = 1_000L
private const val RECHECK_MS = 32L

// Android freezes a cached process after about a minute, and moves its memory
// out. Otherwise an open vault would ask for an unlock. Allow one slower lookup
// after a gap, without changing how long the vault stays eligible.
// The application keeps this timestamp across service rebindings.
internal class LookupBudget {
    private var lastLookup: Long? = null

    fun begin(now: Long, expires: Long): Long {
        val previous = lastLookup
        lastLookup = now
        // Expiry invalidates the request, including its generic Unlock row.
        // Keep the earlier fallback when the extended timer could lose that race.
        if (expires - now <= IDLE_BUDGET_MS) return WARM_BUDGET_MS
        return if (previous == null || now - previous >= IDLE_INTERVAL_MS) {
            IDLE_BUDGET_MS
        } else WARM_BUDGET_MS
    }
}

internal enum class UnlockState { BLOCKED, KEYGUARD, READY }

// The A54 can resume the same field while the keyguard is still disappearing.
// An empty response here can leave the entire form without another request.
internal fun awaitKeyguard(
    state: () -> UnlockState,
    elapsed: () -> Long,
    cancelled: () -> Boolean,
    schedule: (Long, Runnable) -> Unit,
    finish: (Boolean) -> Unit,
) {
    fun check(retrying: Boolean) {
        if (cancelled()) return
        val current = state()
        val remaining = KEYGUARD_BUDGET_MS - elapsed()
        when (current) {
            UnlockState.BLOCKED -> finish(false)
            // A slow form inspection alone must not suppress the ordinary
            // generic fallback. The deadline bounds only a keyguard wait.
            UnlockState.READY -> finish(!retrying || remaining > 0)
            UnlockState.KEYGUARD -> {
                if (remaining <= 0) return finish(false)
                schedule(minOf(RECHECK_MS, remaining), Runnable { check(retrying = true) })
            }
        }
    }
    check(retrying = false)
}

internal class PopupRow(val label: String, val icon: Int, val detail: String? = null)

internal fun Context.unlockRow() = PopupRow(getString(R.string.autofill_unlock), R.drawable.popup_lock)

internal fun Context.row(item: PopupRow) = RemoteViews(packageName, R.layout.popup_row).apply {
    setImageViewResource(R.id.popup_icon, item.icon)
    setTextViewText(R.id.popup_label, item.label)
    setViewVisibility(R.id.popup_detail, if (item.detail == null) View.GONE else View.VISIBLE)
    setTextViewText(R.id.popup_detail, item.detail)
}

internal class PopupService(private val app: PopupApplication) : ContextWrapper(app), AutofillDelegate {
    override fun onFillRequest(request: FillRequest, signal: CancellationSignal, callback: FillCallback) {
        if (signal.isCanceled) return
        val start = SystemClock.elapsedRealtime()
        // Samsung may still ask about the search EditText. Do not supersede
        // the login that launched this private authentication activity.
        val context = request.fillContexts.lastOrNull() ?: return callback.onSuccess(null)
        val structure = context.structure
        if (structure.activityComponent?.packageName == packageName) return callback.onSuccess(null)
        val id = app.begin()
        val form = runCatching { popupForm(structure) }.getOrNull()
        val plan = runCatching { popupPlan(structure, context.focusedId, form) }.getOrNull()
        // The compatibility mode hides passwords, so there is nothing to save.
        val canSave = app.offerSave && request.flags and FillRequest.FLAG_COMPATIBILITY_MODE_REQUEST == 0
        val contexts = request.fillContexts
        val next = plan?.let { app.split.begin(it, contexts, canSave) }
        val delay = plan?.username?.takeIf { canSave && plan.password == null && plan.page == null }
        val ask = canSave && delay == null && plan?.httpAuth != true
        val incoming = if (ask) SaveState.of(request.clientState) else null
        val current = if (ask) runCatching { form?.savePlan() }.getOrNull() else null
        // A later field can replace the last response. Preserve the earlier
        // form's hint as well, then verify both requests again at save time.
        val saving = current ?: incoming?.let { runCatching { savePlan(contexts, it) }.getOrNull() }
        val earlier = when {
            saving == null -> null
            current == null -> incoming
            plan != null -> app.split.earlier(plan, contexts)
            else -> null
        }
        // Android only knows the last answer, so each one has to ask for it.
        fun FillResponse.Builder.finish(): FillResponse {
            if (delay != null) {
                setSaveInfo(SaveInfo.Builder(SaveInfo.SAVE_DATA_TYPE_USERNAME, arrayOf(delay))
                    .setFlags(SaveInfo.FLAG_DELAY_SAVE).build())
                setClientState(SaveState(earlierUsername = delay).toBundle())
            }
            saving?.addTo(this, earlier)
            return build()
        }
        fun nothingToFill() = if (saving != null || delay != null) FillResponse.Builder().finish() else null
        if (plan == null) {
            Log.i(TAG, if (saving == null) "unsupported" else "only saving")
            return callback.onSuccess(nothingToFill())
        }

        val keyboard = if (app.inline) request.inlineSuggestionsRequest else null
        val lookup = app.beginLookup(id, start)
        val budget = lookup ?: WARM_BUDGET_MS
        var done = false
        fun elapsed() = SystemClock.elapsedRealtime() - start
        fun complete(data: Map<*, *>?) {
            if (done) return
            done = true
            signal.setOnCancelListener(null)
            if (signal.isCanceled) return
            if (app.valid(id) && data.isRefused) {
                Log.i(TAG, "refused ${elapsed()}ms")
                return callback.onSuccess(nothingToFill())
            }
            val response = if (data != null && data["id"] == id && app.valid(id) && elapsed() < budget) {
                runCatching {
                    val labels = (data["labels"] as List<*>).map { it as String }
                    require(labels.size <= 2 && (app.previews || labels.isEmpty()))
                    val menu = Menu(id, plan, data, labels, next)
                    val logins = menu.logins
                    val result = offer(menu, keyboard).finish()
                    if (elapsed() < budget && !signal.isCanceled) {
                        app.publish(menu)
                        app.shownRows.add(plan, logins, SystemClock.elapsedRealtime())
                        result
                    } else null
                }.getOrNull()
            } else null
            val fallback = if (response == null && !signal.isCanceled) {
                app.offerUnlock(id, plan, next = next)?.let { offer ->
                    app.shownRows.add(plan, mapOf(offer.token to null), SystemClock.elapsedRealtime())
                    val row = unlockRow()
                    FillResponse.Builder().addDataset(
                        authenticated(plan, row, offer.token, chips(listOf(row), keyboard)[0])
                    ).finish()
                }
            } else null
            val outcome = when {
                response != null -> "offered"
                fallback != null -> "unlock"
                elapsed() >= budget -> "timeout"
                else -> "empty"
            }
            Log.i(TAG, "$outcome ${elapsed()}ms" + if (keyboard != null) " inline" else "")
            if (!signal.isCanceled) callback.onSuccess(response ?: fallback ?: nothingToFill())
        }

        if (lookup == null) {
            // Only a new generic offer may survive this wait. Never look up
            // account rows or resume a selection from before screen off.
            var waited = false
            return awaitKeyguard(
                state = { app.unlockState(id) },
                elapsed = ::elapsed,
                cancelled = {
                    if (signal.isCanceled && waited) Log.i(TAG, "keyguard cancelled")
                    signal.isCanceled
                },
                schedule = { delay, task ->
                    if (!waited) Log.i(TAG, "waiting for keyguard")
                    waited = true
                    app.handler.postDelayed(task, delay)
                },
            ) { ready ->
                if (ready) complete(null)
                else if (!signal.isCanceled) {
                    if (waited) Log.i(TAG, "keyguard blocked ${elapsed()}ms")
                    callback.onSuccess(nothingToFill())
                }
            }
        }
        signal.setOnCancelListener { app.handler.post { complete(null) } }
        val remaining = budget - elapsed()
        if (remaining <= 0) return complete(null)
        app.handler.postDelayed({ complete(null) }, remaining)
        app.matches(id, plan, app.previews && next == null, ::complete)
    }

    /** No exception may leave this, or the process ends and the login with it. */
    override fun onSaveRequest(request: SaveRequest, callback: SaveCallback) {
        val save = runCatching { app.saves.add { typedLogin(request) } }.getOrNull()
        val window = save?.let { runCatching { saveWindow(it.token) }.getOrNull() }
        Log.i(TAG, if (window != null) "save requested" else "save failed")
        // Android disconnects the service soon, so the answer comes first.
        runCatching { if (window != null) callback.onSuccess(window) else callback.onFailure("") }
        save?.start()
    }

    private fun offer(menu: Menu, keyboard: InlineSuggestionsRequest?): FillResponse.Builder {
        val response = FillResponse.Builder()
        val chips = chips(menu.rows, keyboard)
        menu.rows.forEachIndexed { index, item ->
            response.addDataset(authenticated(menu.plan, item, menu.tokens[index], chips[index]))
        }
        return response
    }

    // A keyboard with a broken request must not cost the user the dropdown.
    private fun chips(rows: List<PopupRow>, keyboard: InlineSuggestionsRequest?) =
        runCatching { inlineChips(rows, keyboard) }.getOrElse {
            Log.w(TAG, "inline failed ${it.javaClass.simpleName}")
            emptyMap()
        }

    private fun authenticated(
        plan: PopupPlan, item: PopupRow, token: String, chip: InlinePresentation?,
    ): Dataset {
        val intent = Intent(this, PopupSelectionActivity::class.java)
            .setAction(Intent.ACTION_VIEW).setData(Uri.parse(token))
        val auth = PendingIntent.getActivity(this, 0, intent, PendingIntent.FLAG_MUTABLE)
        val dataset = Dataset.Builder(row(item)).setAuthentication(auth.intentSender)
        chip?.let { dataset.setInlinePresentation(it) }
        plan.fields.forEach { dataset.setValue(it, null) }
        return dataset.build()
    }
}
