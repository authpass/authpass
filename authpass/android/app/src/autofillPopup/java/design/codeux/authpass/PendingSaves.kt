package design.codeux.authpass

import android.app.Activity
import android.content.SharedPreferences
import android.os.CancellationSignal
import android.util.Log
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

private const val CHECK_MS = 10_000L
// Both a freshly unlocked vault and an apparent match in the launcher can
// require a storage refresh. Dart gives up after 50 seconds.
private const val LOAD_MS = 60_000L
private const val NO_WINDOW_MS = 120_000L

/** What the window for one login shows. */
internal sealed interface SaveStep {
    /** Looking for the login, saving it, or waiting until another save is over. */
    object Working : SaveStep

    /** No vault is open. The window can unlock one, see [SaveUnlockActivity]. */
    object Locked : SaveStep

    object AskUsername : SaveStep

    class AskVault(val vaults: List<PasskeyVault>) : SaveStep

    /** The account is saved with another password. More than one if the user has
     * several entries for it. [again] if the user agreed already, but what they saw
     * isn't sure to be the same any more. */
    class AskUpdate(val accounts: List<KnownAccount>, val again: Boolean) : SaveStep

    /** Over, and there is nothing to decide any more. With a [login] it can be undone.
     * [editable] if AuthPass itself has the vault open. */
    class Done(
        val message: String,
        val saved: Boolean,
        val login: KnownAccount? = null,
        val editable: Boolean = false,
    ) : SaveStep

    /** What was saved may still be there. Without a [login] its vault is closed. */
    class UndoFailed(val message: String, val login: KnownAccount?, val retry: Boolean) : SaveStep

    /** [closed] if only AuthPass itself may write, and has to be opened and unlocked
     * for that. */
    class Failed(
        val message: String,
        val retry: Boolean,
        val otherVault: Boolean,
        val closed: Boolean,
    ) : SaveStep
}

/** An entry whose password can be replaced. [handle] stands for the entry as it is
 * now. If it changes, Dart asks again. */
internal class KnownAccount(
    val handle: String,
    val title: String,
    val username: String,
    val vault: PasskeyVault,
) {
    companion object {
        /** Null for anything but a complete list. */
        fun list(data: Any?): List<KnownAccount>? = (data as? List<*>)?.map {
            val row = it as? Map<*, *> ?: return null
            KnownAccount(
                row["handle"] as? String ?: return null,
                row["title"] as? String ?: return null,
                row["username"] as? String ?: return null,
                PasskeyVault.list(listOf(row["vault"]))?.single() ?: return null,
            )
        }
    }
}

/** A login that wasn't stored, or was stored without a window to say so. */
internal class LostLogin(val id: String, val time: Long, val saved: Boolean)

/**
 * The logins for which somebody tapped "Save" in Android's dialog. Android then
 * forgets them, and the website may have accepted the password. So the application
 * owns them, not a window, and none of them may get lost without a word.
 *
 * Each has a marker on disk with a random id and the time, never anything about the
 * login. It goes away once the login is stored or the user gave it up, and a window
 * has shown that. A marker without a login in memory is a lost login, even if
 * Android ended the process.
 */
internal class PendingSaves(private val app: PopupApplication, private val markers: SharedPreferences) {
    private val saves = linkedMapOf<String, PendingSave>()

    /** [read] can fail, so the marker comes first. Android freezes the process
     * right after its answer, so this doesn't wait for a later write. */
    fun add(read: () -> SaveInput): PendingSave {
        val token = UUID.randomUUID().toString()
        mark(token, saved = false)
        // An exception can contain the form, so not even its message is logged.
        val input = runCatching(read).getOrDefault(SaveProblem.UNCLEAR)
        return PendingSave(app, this, token, input).also { saves[token] = it }
    }

    fun find(token: String?) = saves[token]

    /** Something was written. All that waited look again. The first of them that
     * still has something to write does so, and the others wait for it. */
    fun next() = saves.values.filter { it.waiting }.forEach(PendingSave::resume)

    /** Somebody opened AuthPass or unlocked it, maybe because the window asked for that. */
    fun bringBack() {
        saves.values.firstOrNull { it.canComeBack }?.bringBack()
    }

    /** AuthPass closed its vaults. A save doesn't need it any more then. */
    fun vaultClosed() = saves.values.toList().forEach(PendingSave::vaultClosed)

    /** The screen went off. */
    fun lock() = saves.values.toList().forEach(PendingSave::lock)

    fun mark(token: String, saved: Boolean) {
        val time = markers.getString(token, null)?.substringBefore(' ') ?: System.currentTimeMillis().toString()
        markers.edit().putString(token, if (saved) "$time saved" else time).commit()
    }

    /** Forgets the values. The marker stays unless the user [knows] how it ended. */
    fun remove(token: String, knows: Boolean) {
        saves.remove(token)
        if (knows) forget(listOf(token))
    }

    fun lost(): List<LostLogin> = markers.all.filterKeys { it !in saves }.mapNotNull { (id, value) ->
        val parts = (value as? String).orEmpty().split(' ')
        parts[0].toLongOrNull()?.let { LostLogin(id, it, saved = parts.size > 1) }
    }.sortedBy { it.time }

    /** A window has shown them. */
    fun forget(ids: List<String>) {
        val edit = markers.edit()
        ids.forEach(edit::remove)
        edit.commit()
    }
}

/** One of the [PendingSaves]. Windows only draw its [step]. */
internal class PendingSave(
    private val app: PopupApplication,
    private val saves: PendingSaves,
    val token: String,
    input: SaveInput,
) {
    /** What was typed, until it is stored or given up. */
    var login = input as? TypedLogin
        private set
    private val problem = input as? SaveProblem
    val site = login?.site?.domain
    val requester = login?.requester

    /** Whether the user wants to replace a password, which hasn't happened yet. */
    private var agreed = false

    /** Kept here, so that turning the phone doesn't lose what somebody typed. */
    var draft = ""
    private var username = login?.username

    /** Whether the user said that there is no username. */
    private var withoutUsername = false
    private var vaults = emptyList<PasskeyVault>()

    /** The one the user picked. */
    private var vault: PasskeyVault? = null

    /** Whether the user has to pick the vault, even if only one is left. */
    private var pickVault = false

    /** Whether [vault] has the login already, but AuthPass opened its vaults meanwhile
     * and could have an old copy of it. */
    private var stored = false

    /** From Dart, in the language of the user. */
    var texts: Map<*, *> = emptyMap<Any, Any>()
        private set
    var step: SaveStep = SaveStep.Working
        private set(value) {
            cancelCopy()
            field = value
            // These say themselves why it asks again.
            if (value is SaveStep.Failed || value === SaveStep.Locked) agreed = false
            seen = false
            show()
        }

    /** Whether the window was in front with this [step]. */
    private var seen = false

    /** Until something else is written. Before that the vault is busy, and could
     * show a login that doesn't get stored in the end. */
    var waiting = false
        private set
    var writing = false
        private set
    private var over = false
    private var window: SaveActivity? = null

    /** On top of [window], from the master password until the login is saved. */
    private var unlock: SaveUnlockActivity? = null

    /** The vaults which are open in [unlock]. */
    private var unlocked: MethodChannel? = null
    val isUnlocked get() = unlocked != null

    /** Whether the window may open [unlock] without being asked. Only after the user
     * did something, so that nobody has to fight against it. */
    private var opensUnlock = true

    /** Where the last check looked. The answers of earlier ones don't count. */
    private var checked: MethodChannel? = null
    private var checks = 0
    private val alone = Runnable { closeWithoutWindow() }

    init {
        app.handler.postDelayed(alone, NO_WINDOW_MS)
    }

    /** Doesn't wait for a window, because there may never be one. */
    fun start() {
        if (over || waiting || writing) return
        step = SaveStep.Working
        // Called from Android's save request, where an exception ends the process.
        runCatching { check() }.onFailure { fail("error") }
    }

    fun resume() {
        waiting = false
        start()
    }

    private fun check() {
        val typed = login
        if (typed == null) {
            val text = if (problem == SaveProblem.DIFFERENT) "different" else "unreadable"
            val channel = app.openVault() ?: return fail(text, retry = false)
            channel.ask(app.handler, "loginTexts", emptyMap(), CHECK_MS) {
                take(it)
                fail(text, retry = false)
            }
            return
        }
        if (app.vaultSaving) {
            waiting = true
            return
        }
        val channel = channel() ?: return noVault()
        checked = channel
        val check = ++checks
        // What was just written may not be in the copy which AuthPass has.
        val arguments = arguments(typed) + ("load" to stored)
        channel.ask(app.handler, "loginCheck", arguments, LOAD_MS) {
            if (check != checks) return@ask
            val data = take(it)
            // Another one can have started to write meanwhile, so that the vault was busy.
            if (app.vaultSaving && (data == null || data["outcome"] == "failed")) waiting = true else answer(data)
        }
    }

    /** Where the vaults are open. Nobody else may write what AuthPass itself has open. */
    private fun channel(): MethodChannel? = when (val writer = app.vaultWriter(this)) {
        is VaultWriter.Launcher -> writer.channel.also { closeUnlock() }
        VaultWriter.Window -> unlocked
        VaultWriter.Nobody -> null
    }

    /** Whether the vaults are still open where the last check looked. */
    private val open get() = checked != null && (checked === unlocked || checked === app.openVault())

    private fun noVault() {
        if (app.vaultWriter(this) === VaultWriter.Window) return ask(SaveStep.Locked)
        closeUnlock()
        fail("closed")
    }

    private fun arguments(typed: TypedLogin) = mapOf(
        "save" to token,
        "requester" to typed.requester,
        "webDomains" to listOfNotNull(typed.site?.toMap()),
        "trustedBrowser" to (typed.site != null),
        "webTargetsCovered" to (typed.site != null),
        "appName" to if (typed.site == null) app.permissions.name(typed.requester) else null,
        "username" to username,
        "password" to typed.password,
        "vault" to target?.id,
    )

    private fun take(reply: Any?): Map<*, *>? {
        val data = reply as? Map<*, *>
        (data?.get("texts") as? Map<*, *>)?.let { texts = it }
        return data
    }

    /** [updating] if the user agreed to replace a password. */
    private fun answer(data: Map<*, *>?, updating: Boolean = false) {
        if (over) return
        val outcome = data?.get("outcome") as? String
        val message = data?.get("message") as? String
        Log.i(TAG, "save $outcome")
        when (outcome) {
            "new" -> {
                vaults = PasskeyVault.list(data["vaults"]).orEmpty()
                if (vaults.isEmpty()) return fail("error")
                val before = vault
                if (stored) {
                    // Only AuthPass can have an old copy, and it opened only other vaults.
                    // The unlock window has to look into the right one.
                    if (data["open"] != true) return if (checked === unlocked) openAnother() else saved()
                    if (vaults.none { it.id == before?.id }) return fail("error")
                }
                // Never replace the one the user picked, if it can't take the login now.
                vault = vaults.firstOrNull { it.id == before?.id }
                if (before != null && vault == null || data["others"] == true) pickVault = true
                val question = question()
                if (question is SaveStep.AskVault && !open) return noVault()
                if (question != null) ask(question) else write()
            }
            "saved" -> saved(KnownAccount.list(listOf(data["account"]))?.single())
            "same", "known" -> {
                val accounts = KnownAccount.list(data["accounts"]).orEmpty()
                when {
                    stored && outcome == "same" -> saved()
                    // It was compared without one, so it can be another account.
                    needsUsername -> ask(SaveStep.AskUsername)
                    outcome == "same" -> done(message ?: app.saveText(texts, "error"), saved = false)
                    accounts.isEmpty() -> fail("error", message, otherVault = false)
                    // It would show what is in the vault.
                    !open -> noVault()
                    else -> ask(SaveStep.AskUpdate(accounts, again = agreed))
                }
            }
            "refused" -> fail("error", message, retry = false)
            // In another vault there would be two logins for this account.
            else -> fail("error", message, otherVault = !updating)
        }
    }

    private fun saved(login: KnownAccount? = null) =
        done(app.saveText(texts, "saved").replace("{vault}", target?.name.orEmpty()), saved = true, login)

    private val needsUsername get() = username == null && !withoutUsername

    /** Where to save it. Null if the user has to decide. */
    private val target get() = vault ?: vaults.singleOrNull().takeIf { !pickVault }

    /** The only place that decides whether a new login asks anything. */
    private fun question(): SaveStep? = when {
        needsUsername -> SaveStep.AskUsername
        target == null -> SaveStep.AskVault(vaults)
        else -> null
    }

    private fun ask(question: SaveStep) {
        step = question
        // Nobody can answer it.
        if (closed) end(knows = false)
    }

    /** The account can be saved already, so this looks again. */
    fun answerUsername(value: String?) {
        if (step !== SaveStep.AskUsername) return
        username = value?.takeIf { it.isNotBlank() }
        withoutUsername = username == null
        opensUnlock = true
        start()
    }

    fun answerVault(value: PasskeyVault) {
        if (step !is SaveStep.AskVault) return
        vault = value
        opensUnlock = true
        write()
    }

    fun answerUpdate(account: KnownAccount) {
        if (step !is SaveStep.AskUpdate) return
        agreed = true
        opensUnlock = true
        write(account)
    }

    /** An attempt that seemed to fail can have reached the storage. */
    fun retry(otherVault: Boolean = false) {
        if (step !is SaveStep.Failed) return
        opensUnlock = true
        if (otherVault) {
            vault = null
            pickVault = true
            if (vaults.size < 2 && unlocked != null) return openAnother()
        }
        start()
    }

    /** A new login, unless the user wants to [update] one. */
    private fun write(update: KnownAccount? = null) {
        val typed = login
        if (over || typed == null) return
        step = SaveStep.Working
        val channel = channel()
        if (channel == null) {
            if (!app.vaultSaving) return noVault()
            // Asks about an update again, because the other one can change the entry.
            waiting = true
            return
        }
        // AuthPass or another window has the vaults now. They can be other ones.
        if (channel !== checked) return start()
        // From now on only the user may choose another one.
        vault = update?.vault ?: target
        val method = if (update == null) "loginSave" else "loginUpdate"
        change(channel, method, arguments(typed) + ("handle" to update?.handle)) { data, disturbed ->
            // Somebody deleted the entry meanwhile. It is saved in a new one then.
            val again = disturbed || data?.get("outcome") == "new"
            if (!again) answer(data, updating = update != null)
            else if (data?.get("outcome") == "saved") stored = true
            again
        }
    }

    /** Lets Dart write the vault. [answer] comes before the next one gets its turn, and
     * says whether to look again afterwards. */
    private fun change(
        channel: MethodChannel,
        method: String,
        arguments: Map<String, Any?>,
        answer: (data: Map<*, *>?, disturbed: Boolean) -> Boolean,
    ) {
        writing = true
        val above = unlock
        above?.beginSaving()
        show()
        val version = app.vaultVersion
        val stop = channel.ask(app.handler, method, arguments, SAVE_MS) {
            writing = false
            val data = take(it)
            // If AuthPass opened the vault meanwhile, its next save could take the change
            // back. Only AuthPass can tell, so ask there.
            val disturbed = above != null &&
                (app.vaultVersion != version || app.vaultWriter(this) !== VaultWriter.Window)
            var again = false
            try {
                again = answer(data, disturbed)
            } finally {
                app.endVaultSave(this)
                above?.endSaving()
            }
            if (again) start()
        }
        app.beginVaultSave(this, channel, stop)
    }

    /** Removes the new login again, or puts the old password back. Dart knows both. */
    fun undo() {
        val login = when (val now = step) {
            is SaveStep.Done -> now.login
            is SaveStep.UndoFailed -> now.login.takeIf { now.retry }
            else -> null
        }
        if (over || login == null) return
        val channel = channel()
        if (channel == null || channel !== checked) return undoFailed(login, retry = app.vaultSaving && open)
        step = SaveStep.Working
        change(channel, "loginUndo", mapOf("save" to token)) { data, disturbed ->
            val outcome = data?.get("outcome")
            Log.i(TAG, "undo $outcome")
            if (over) Unit
            else if (outcome == "undone" && !disturbed) {
                step = SaveStep.Done(app.saveText(texts, "undone"), saved = true)
                if (closed) end(knows = true)
            } else {
                // AuthPass can have an old copy. Without an answer nobody knows what storage
                // did, but Dart looks first.
                // AuthPass can have closed only this vault, and nobody may see its entry then.
                val gone = outcome == "closed"
                undoFailed(login.takeUnless { gone }, data?.get("message") as? String,
                    retry = outcome != "changed" && !gone && !disturbed && open)
            }
            false
        }
    }

    private fun undoFailed(login: KnownAccount?, message: String? = null, retry: Boolean) {
        // Until a window has shown it.
        saves.mark(token, saved = true)
        step = SaveStep.UndoFailed(message ?: app.saveText(texts, "undo_failed"), login?.takeIf { open }, retry)
        if (closed) end(knows = false)
    }

    /** Opens the form in AuthPass. */
    fun edit() {
        if ((step as? SaveStep.Done)?.editable != true) return
        if (!open) return closeVault()
        checked?.invokeMethod("editLogin", mapOf("save" to token))
        window?.run { startActivity(packageManager.getLaunchIntentForPackage(packageName)) }
        close()
    }

    /** Nobody can undo anything now, or may see what is in the vault. */
    private fun closeVault() {
        when (val now = step) {
            is SaveStep.Done -> if (now.login != null) step = SaveStep.Done(now.message, now.saved)
            is SaveStep.UndoFailed -> if (now.login != null) step = SaveStep.UndoFailed(now.message, null, retry = false)
            else -> Unit
        }
    }

    private fun fail(text: String, message: String? = null, retry: Boolean = true, otherVault: Boolean = true) {
        if (over) return
        step = SaveStep.Failed(message ?: app.saveText(texts, text), retry,
            // It would be there twice.
            otherVault = otherVault && retry && !stored && (vaults.size > 1 || unlocked != null),
            closed = text == "closed")
        // Nothing can bring its window back.
        if (closed) end(knows = false)
    }

    private fun done(message: String, saved: Boolean, login: KnownAccount? = null) {
        this.login = null
        draft = ""
        // It is in the vault, also if it was there before.
        saves.mark(token, saved = true)
        step = SaveStep.Done(message, saved, login.takeIf { open }, editable = checked !== unlocked)
        if (closed) end(knows = false)
    }

    private var closed = false

    fun attach(activity: SaveActivity) {
        val before = window
        window = activity
        app.handler.removeCallbacks(alone)
        // Android opened its own late, after AuthPass did.
        if (before !== activity) before?.finishAndRemoveTask()
    }

    private fun show() {
        window?.show()
        unlock?.show()
    }

    /** The user wants to unlock a vault. AuthPass can have opened one by now. */
    fun openVault() {
        opensUnlock = true
        start()
    }

    /** Whether the window should open [unlock] now. */
    fun takeUnlock(): Boolean {
        if (step !== SaveStep.Locked || unlock != null || !opensUnlock) return false
        opensUnlock = false
        return true
    }

    /** False if nobody needs this window. */
    fun attach(activity: SaveUnlockActivity): Boolean {
        if (over || step !== SaveStep.Locked || unlock != null) return false
        unlock = activity
        return true
    }

    /** Somebody unlocked a vault in this window. */
    fun opened(activity: SaveUnlockActivity, channel: MethodChannel) {
        if (over || unlock !== activity) return
        unlocked = channel
        start()
        // It can still wait for another one.
        activity.show()
    }

    /** The user wants the login in a vault that is still closed. */
    private fun openAnother() {
        unlocked = null
        step = SaveStep.Locked
        unlock?.openAnother()
    }

    /** The window closes, and its vaults with it. */
    fun detach(activity: SaveUnlockActivity) {
        if (unlock !== activity) return
        unlock = null
        unlocked = null
        // Whatever was wanted last, the user left this window, or it locked.
        opensUnlock = false
        if (writing) return app.vaultSaveLost(this)
        // The reason for a failure stays, and so does the result. A question can name
        // the vaults, so it has to wait until they are open again.
        if (over || waiting || step is SaveStep.Failed) return
        if (step is SaveStep.Done || step is SaveStep.UndoFailed) return closeVault()
        checks++
        ask(SaveStep.Locked)
    }

    /** Never called while it writes. */
    private fun closeUnlock() {
        val activity = unlock ?: return
        unlock = null
        unlocked = null
        activity.finish()
    }

    private var copying: CancellationSignal? = null

    fun cancelCopy() {
        val signal = copying
        copying = null
        signal?.cancel()
    }

    /** A prompt is good for one tap in the front window of this save only.
     * Cancelling it leaves the login here, ready for another attempt. */
    fun copyPassword(activity: Activity, title: String, unavailable: () -> Unit) {
        fun current() = !over && login != null && (step === SaveStep.Locked || step is SaveStep.Failed) &&
            (unlock ?: window) === activity && !activity.isFinishing && !activity.isDestroyed &&
            (unlock?.resumed ?: window?.resumed) == true && app.deviceUnlocked()

        if (!current() || copying != null) return
        fun copy() {
            login?.let { SecretClipboard.copy(activity, it.password) }
        }
        // Only a failed attempt with its vault session still open can copy
        // directly. An unrelated launcher or a retained window isn't enough.
        if (step is SaveStep.Failed && open) return copy()
        val signal = CancellationSignal()
        copying = signal
        activity.verifyUser(title, null, signal) { result ->
            if (copying !== signal) return@verifyUser
            copying = null
            if (!current()) return@verifyUser
            when (result) {
                UserCheck.VERIFIED -> copy()
                UserCheck.UNAVAILABLE -> unavailable()
                UserCheck.CANCELLED -> Unit
            }
        }
    }

    fun lock() {
        cancelCopy()
        unlock?.lock()
    }

    fun vaultClosed() {
        cancelCopy()
        if (checked !== unlocked) closeVault()
        // Both questions name open vaults.
        val hides = (step is SaveStep.AskUpdate || step is SaveStep.AskVault) && checked !== unlocked
        if (hides) opensUnlock = false
        if (hides || (step as? SaveStep.Failed)?.closed == true) start()
    }

    private var cameBack = false

    /** The window says that it comes back once the vault is open. Otherwise only once,
     * because whoever leaves it again wants to do something else. Somebody who read why
     * it failed may be in AuthPass to change that. */
    val canComeBack: Boolean get() {
        if (window?.resumed == true || unlock?.resumed == true) return false
        return when (val now = step) {
            SaveStep.Working -> false
            SaveStep.Locked -> true
            is SaveStep.Failed -> now.closed || !seen && !cameBack
            else -> !cameBack
        }
    }

    fun bringBack() {
        cameBack = true
        // The vault can be open by now.
        if (step === SaveStep.Locked || (step as? SaveStep.Failed)?.retry == true) start()
        app.bringSaveWindow(token)
    }

    /** The window is in front. */
    fun shown() {
        seen = true
        // The user has seen how it ended.
        if (step is SaveStep.Done || step is SaveStep.UndoFailed) saves.forget(listOf(token))
    }

    /** The user is done with the window, or doesn't want to save any more. While it
     * writes, nobody can take that back. */
    fun close(): Boolean {
        if (writing) return false
        val below = window
        end(knows = true)
        below?.finishAndRemoveTask()
        return true
    }

    /** [finishing] if it never comes back. The user didn't ask for that. */
    fun detach(activity: SaveActivity, finishing: Boolean) {
        if (window !== activity) return
        window = null
        if (over) return
        if (!finishing) {
            app.handler.postDelayed(alone, NO_WINDOW_MS)
            return
        }
        closed = true
        // Otherwise it goes on as long as there is nothing to ask.
        if (step !== SaveStep.Working) end(knows = false)
    }

    /** While it writes, or waits until another one has written, there is still a way to
     * save it. Neither takes longer than a write may. */
    private fun closeWithoutWindow() {
        // Android can remove the window below the one where somebody types a password.
        if (step === SaveStep.Working || unlock != null) app.handler.postDelayed(alone, NO_WINDOW_MS)
        else end(knows = false)
    }

    private fun end(knows: Boolean) {
        if (over) return
        cancelCopy()
        Log.i(TAG, if (knows) "save closed" else "save without a window")
        over = true
        waiting = false
        login = null
        draft = ""
        username = null
        app.handler.removeCallbacks(alone)
        // Dart remembers the entries, and an old password.
        if (open) checked?.invokeMethod("forgetLogin", mapOf("save" to token))
        closeUnlock()
        saves.remove(token, knows)
    }
}
