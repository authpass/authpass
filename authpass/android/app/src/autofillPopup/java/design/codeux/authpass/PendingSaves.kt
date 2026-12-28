package design.codeux.authpass

import android.content.SharedPreferences
import android.util.Log
import java.util.UUID

private const val CHECK_MS = 10_000L
private const val NO_WINDOW_MS = 120_000L

/** What the window for one login shows. */
internal sealed interface SaveStep {
    /** Looking for the login, saving it, or waiting until another save is over. */
    object Working : SaveStep

    object AskUsername : SaveStep

    class AskVault(val vaults: List<PasskeyVault>) : SaveStep

    /** Over, and there is nothing to decide any more. */
    class Done(val message: String, val saved: Boolean) : SaveStep

    /** [closed] if AuthPass only has to be opened and unlocked. */
    class Failed(
        val message: String,
        val retry: Boolean,
        val otherVault: Boolean,
        val closed: Boolean,
    ) : SaveStep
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

    /** From Dart, in the language of the user. */
    var texts: Map<*, *> = emptyMap<Any, Any>()
        private set
    var step: SaveStep = SaveStep.Working
        private set(value) {
            field = value
            seen = false
            window?.show()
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
        val channel = app.openVault() ?: return fail("closed")
        channel.ask(app.handler, "loginCheck", arguments(typed), CHECK_MS) {
            val data = take(it)
            // Another one can have started to write meanwhile, so that the vault was busy.
            if (app.vaultSaving && (data == null || data["outcome"] == "failed")) waiting = true else answer(data)
        }
    }

    private fun arguments(typed: TypedLogin) = mapOf(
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

    private fun answer(data: Map<*, *>?) {
        if (over) return
        val outcome = data?.get("outcome") as? String
        val message = data?.get("message") as? String
        Log.i(TAG, "save $outcome")
        when (outcome) {
            "new" -> {
                vaults = PasskeyVault.list(data["vaults"]).orEmpty()
                if (vaults.isEmpty()) return fail("error")
                // Never replace the one the user picked, if it can't take the login now.
                val before = vault
                vault = vaults.firstOrNull { it.id == before?.id }
                if (before != null && vault == null || data["others"] == true) pickVault = true
                question()?.let { ask(it) } ?: write()
            }
            "saved" -> done(app.saveText(texts, "saved").replace("{vault}", target?.name.orEmpty()), saved = true)
            // It was compared without a username, so it can be another account.
            "same", "known" -> if (needsUsername) ask(SaveStep.AskUsername)
                else if (outcome == "same") done(message ?: app.saveText(texts, "error"), saved = false)
                else fail("error", message, retry = false)
            "refused" -> fail("error", message, retry = false)
            else -> fail("error", message)
        }
    }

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
        start()
    }

    fun answerVault(value: PasskeyVault) {
        if (step !is SaveStep.AskVault) return
        vault = value
        write()
    }

    /** An attempt that seemed to fail can have reached the storage. */
    fun retry(otherVault: Boolean = false) {
        if (step !is SaveStep.Failed) return
        if (otherVault) {
            vault = null
            pickVault = true
        }
        start()
    }

    private fun write() {
        val typed = login
        if (over || typed == null) return
        step = SaveStep.Working
        val writer = app.vaultWriter(this)
        if (writer !is VaultWriter.Launcher) {
            if (!app.vaultSaving) return fail("closed")
            waiting = true
            return
        }
        // From now on only the user may choose another one.
        vault = target
        writing = true
        window?.show()
        val stop = writer.channel.ask(app.handler, "loginSave", arguments(typed), SAVE_MS) {
            writing = false
            try {
                // Before the next one gets its turn.
                answer(take(it))
            } finally {
                app.endVaultSave(this)
            }
        }
        app.beginVaultSave(this, writer.channel, stop)
    }

    private fun fail(text: String, message: String? = null, retry: Boolean = true) {
        if (over) return
        step = SaveStep.Failed(message ?: app.saveText(texts, text), retry,
            otherVault = retry && vaults.size > 1, closed = text == "closed")
        // Nothing can bring its window back.
        if (closed) end(knows = false)
    }

    private fun done(message: String, saved: Boolean) {
        login = null
        draft = ""
        // It is in the vault, also if it was there before.
        saves.mark(token, saved = true)
        step = SaveStep.Done(message, saved)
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

    private var cameBack = false

    /** The window says that it comes back once the vault is open. Otherwise only once,
     * because whoever leaves it again wants to do something else. Somebody who read why
     * it failed may be in AuthPass to change that. */
    val canComeBack: Boolean get() {
        if (window?.resumed == true) return false
        return when (val now = step) {
            SaveStep.Working -> false
            is SaveStep.Failed -> now.closed || !seen && !cameBack
            else -> !cameBack
        }
    }

    fun bringBack() {
        cameBack = true
        // The vault can be open by now.
        if ((step as? SaveStep.Failed)?.retry == true) start()
        app.bringSaveWindow(token)
    }

    /** The window is in front. */
    fun shown() {
        seen = true
        // The user has seen how it ended.
        if (step is SaveStep.Done) saves.forget(listOf(token))
    }

    /** The user is done with the window, or doesn't want to save any more. While it
     * writes, nobody can take that back. */
    fun close(): Boolean {
        if (writing) return false
        end(knows = true)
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
        if (step === SaveStep.Working) app.handler.postDelayed(alone, NO_WINDOW_MS) else end(knows = false)
    }

    private fun end(knows: Boolean) {
        if (over) return
        Log.i(TAG, if (knows) "save closed" else "save without a window")
        over = true
        waiting = false
        login = null
        draft = ""
        username = null
        app.handler.removeCallbacks(alone)
        saves.remove(token, knows)
    }
}
