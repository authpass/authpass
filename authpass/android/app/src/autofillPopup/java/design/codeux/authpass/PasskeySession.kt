package design.codeux.authpass

import android.app.Activity
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Handler
import android.os.SystemClock
import android.util.Log
import androidx.annotation.RequiresApi
import androidx.credentials.provider.BeginGetCredentialResponse
import androidx.credentials.provider.BeginGetPublicKeyCredentialOption
import androidx.credentials.provider.PublicKeyCredentialEntry
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONException
import org.json.JSONObject
import java.lang.ref.WeakReference
import java.util.UUID

internal const val PASSKEY_GET = "design.codeux.authpass.PASSKEY_GET"
internal const val PASSKEY_CREATE = "design.codeux.authpass.PASSKEY_CREATE"
internal const val PASSKEY_UNLOCK = "design.codeux.authpass.PASSKEY_UNLOCK"
internal const val PASSKEY_ID = "id"
internal const val PASSKEY_ACCOUNT = "account"
internal const val PASSKEY_GRANT = "grant"
private const val REQUEST_MS = 60_000L
// Time to enter a master password, as for passwords.
private const val WINDOW_MS = 120_000L

internal class PasskeyRow(val id: String, val username: String, val title: String, val verified: Boolean) {
    companion object {
        /** Null for anything but a complete list. */
        fun list(data: Any?): List<PasskeyRow>? = (data as? List<*>)?.map {
            val row = it as? Map<*, *> ?: return null
            PasskeyRow(
                row["id"] as? String ?: return null,
                (row["username"] as? String)?.takeIf(String::isNotEmpty) ?: return null,
                row["title"] as? String ?: return null,
                row["verified"] == true,
            )
        }
    }
}

private val siteName = Regex("[a-z0-9._-]{1,253}")

internal fun isPasskeySite(text: String) = siteName.matches(text)

/** The site is shown before the caller is verified, so it must not be able to
 * carry a message. Browsers always pass a lowercase ASCII host name. */
internal fun passkeySite(request: String): String? = try {
    JSONObject(request).optString("rpId").takeIf(::isPasskeySite)
} catch (_: JSONException) {
    null
}

/** Unlocking for a request lets the user finish exactly that request, once. */
internal class PasskeyGrant(
    private val caller: String,
    private val site: String,
    private val verified: Set<String>,
    private val expires: Long,
) {
    /** Travels only in the rows offered after this unlock. */
    val token = UUID.randomUUID().toString()

    fun accepts(token: String?, caller: String, site: String, time: Long) =
        token == this.token && caller == this.caller && site == this.site && time < expires

    fun verified(id: String) = id in verified
}

/**
 * Holds the engine that unlocked a vault for a passkey request until the user
 * has chosen a passkey. It never serves password requests, and password reuse
 * neither extends nor needs it. All access is on the main looper.
 */
internal class PasskeySession(private val handler: Handler) {
    private class Held(val engine: FlutterEngine, val grant: PasskeyGrant)

    private var held: Held? = null
    // Offered to Android, but the closing window still owns the engine.
    private var pending: PasskeyGrant? = null
    private val expire = Runnable { release() }
    private var window = WeakReference<Activity>(null)
    private val close = Runnable { closeWindow() }

    // A window that saves a vault closes itself soon, whatever happens.
    private val saving get() = (window.get() as? VaultSaver)?.saving == true

    /** The window may hold an open vault, so it must not outlive the request.
     * A new request replaces the old one and closes its window. */
    fun track(activity: Activity) {
        handler.removeCallbacks(close)
        window.get()?.takeIf { it !== activity && !it.isFinishing && !saving }?.finish()
        window = WeakReference(activity)
        handler.postDelayed(close, WINDOW_MS)
    }

    fun untrack(activity: Activity) {
        if (window.get() !== activity) return
        window.clear()
        handler.removeCallbacks(close)
    }

    fun closeWindow() {
        pending = null
        handler.removeCallbacks(close)
        if (saving) return
        window.get()?.finish()
        window.clear()
    }

    fun grant(caller: String, site: String, rows: List<PasskeyRow>) = PasskeyGrant(
        caller, site, rows.filter { it.verified }.map { it.id }.toSet(),
        SystemClock.elapsedRealtime() + REQUEST_MS,
    )

    fun expect(grant: PasskeyGrant?) {
        pending = grant
    }

    /** Whether the engine for this choice is still about to arrive. */
    fun expects(token: String?, caller: String, site: String) =
        pending?.accepts(token, caller, site, SystemClock.elapsedRealtime()) == true

    /** False if nobody waits for this engine any more. */
    fun retain(engine: FlutterEngine, grant: PasskeyGrant): Boolean {
        if (pending !== grant) return false
        pending = null
        release()
        val value = Held(engine, grant)
        held = value
        engine.popupChannel().setMethodCallHandler { call, result ->
            result.success(null)
            if (call.method == "open" && call.arguments != true && held === value) release()
        }
        handler.postDelayed(expire, REQUEST_MS)
        return true
    }

    /** Ownership moves to the caller, who must call [finish]. */
    fun take(token: String?, caller: String, site: String): Pair<FlutterEngine, PasskeyGrant>? {
        // Too late now. The user will unlock again.
        if (expects(token, caller, site)) pending = null
        val value = held ?: return null
        if (!value.grant.accepts(token, caller, site, SystemClock.elapsedRealtime())) return null
        held = null
        handler.removeCallbacks(expire)
        value.engine.popupChannel().setMethodCallHandler(null)
        return value.engine to value.grant
    }

    fun finish(engine: FlutterEngine) {
        // Let any platform channel handler finish first.
        handler.post { engine.destroy() }
    }

    fun release() {
        pending = null
        val value = held ?: return
        held = null
        handler.removeCallbacks(expire)
        value.engine.popupChannel().setMethodCallHandler(null)
        finish(value.engine)
    }
}

/** Calls Dart and always replies once, with null after a failure or timeout.
 * The result stops waiting, for an engine that is gone and will not reply. */
internal fun MethodChannel.ask(
    handler: Handler,
    method: String,
    args: Map<String, Any?>,
    timeout: Long,
    reply: (Any?) -> Unit,
): () -> Unit {
    var done = false
    fun finish(value: Any?) {
        if (done) return
        done = true
        reply(value)
    }
    handler.postDelayed({ finish(null) }, timeout)
    invokeMethod(method, args, object : MethodChannel.Result {
        override fun success(result: Any?) = finish(result)
        override fun error(code: String, message: String?, details: Any?) = finish(null)
        override fun notImplemented() = finish(null)
    })
    return { finish(null) }
}

internal fun MethodChannel.passkeys(
    handler: Handler,
    request: String,
    timeout: Long,
    reply: (List<PasskeyRow>?) -> Unit,
) {
    ask(handler, "passkeyMatches", mapOf("request" to request), timeout) {
        reply(PasskeyRow.list(it))
    }
}

internal fun PopupApplication.signPasskey(
    channel: MethodChannel,
    request: String,
    site: String,
    id: String,
    proof: PasskeyProof,
    reply: (String?) -> Unit,
) {
    // Checking the caller can take a while. The phone may be locked by now.
    if (!deviceUnlocked()) return reply(null)
    val args = mutableMapOf<String, Any?>("request" to request, "site" to site, "id" to id)
    when (proof) {
        is PasskeyProof.Browser -> args["hash"] = proof.hash
        is PasskeyProof.App -> args["origin"] = proof.origin
    }
    channel.ask(handler, "passkeySign", args, 10_000) {
        Log.i(TAG, if (it is String) "passkey signed" else "passkey failed")
        reply(it as? String)
    }
}

/** Android adds the request to the intent, so it has to be mutable. It is not
 * one-shot: after a cancelled check, Android offers the same row again. Each
 * use verifies the user again. */
private fun Context.passkeyIntent(intent: Intent): PendingIntent = PendingIntent.getActivity(
    this, 0,
    // Unique data keeps every offered row apart.
    intent.setData(Uri.parse("authpass-passkey:" + UUID.randomUUID())),
    PendingIntent.FLAG_MUTABLE,
)

@RequiresApi(34)
internal fun Context.unlockPasskeys(): PendingIntent = passkeyIntent(
    Intent(this, PasskeyUnlockActivity::class.java).setAction(PASSKEY_UNLOCK)
)

@RequiresApi(34)
internal fun Context.createPasskey(): PendingIntent = passkeyIntent(
    Intent(this, PasskeyActivity::class.java).setAction(PASSKEY_CREATE)
)

@RequiresApi(34)
internal fun Context.offerPasskeys(
    rows: List<PasskeyRow>,
    option: BeginGetPublicKeyCredentialOption,
    grant: PasskeyGrant? = null,
) = BeginGetCredentialResponse(credentialEntries = rows.map { row ->
    val intent = Intent(this, PasskeyActivity::class.java).setAction(PASSKEY_GET)
        .putExtra(PASSKEY_ID, row.id).putExtra(PASSKEY_ACCOUNT, row.username)
        .putExtra(PASSKEY_GRANT, grant?.token)
    PublicKeyCredentialEntry.Builder(this, row.username, passkeyIntent(intent), option)
        .setDisplayName(row.title.takeIf { it.isNotEmpty() && it != row.username } ?: "")
        .setIcon(Icon.createWithResource(this, R.drawable.ic_logo))
        .setAutoSelectAllowed(false)
        .build()
})
