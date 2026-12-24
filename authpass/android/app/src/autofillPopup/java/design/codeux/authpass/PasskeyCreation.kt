package design.codeux.authpass

import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.os.CancellationSignal
import android.util.Log
import android.view.ContextThemeWrapper
import androidx.annotation.RequiresApi
import androidx.credentials.CreatePublicKeyCredentialRequest
import androidx.credentials.CreatePublicKeyCredentialResponse
import androidx.credentials.exceptions.CreateCredentialCancellationException
import androidx.credentials.exceptions.CreateCredentialException
import androidx.credentials.exceptions.domerrors.InvalidStateError
import androidx.credentials.exceptions.publickeycredential.CreatePublicKeyCredentialDomException
import androidx.credentials.provider.CallingAppInfo
import androidx.credentials.provider.PendingIntentHandler
import io.flutter.plugin.common.MethodChannel
import org.json.JSONException
import org.json.JSONObject

private const val ES256 = -7
// Closing the unlock window stops its engine. A write that storage already has
// could then still finish and replace what the next attempt saved. Dart limits
// the time before it writes, so this is only for storage that never answers.
private const val SAVE_MS = 300_000L
private const val SLOW_MS = 20_000L

/** The site that wants a passkey, or null if AuthPass cannot create one for it.
 * AuthPass is not offered then, so that another provider can answer. */
internal fun newPasskeySite(request: String): String? = try {
    val json = JSONObject(request)
    val accepted = json.optJSONArray("pubKeyCredParams")
    json.optJSONObject("rp")?.optString("id")?.takeIf(::isPasskeySite)?.takeIf {
        accepted != null && (0 until accepted.length()).any { accepted.optJSONObject(it)?.optInt("alg") == ES256 }
    }
} catch (_: JSONException) {
    null
}

internal class PasskeyVault(val id: String, val name: String, val verified: Boolean) {
    companion object {
        /** Null for anything but a complete list. */
        fun list(data: Any?): List<PasskeyVault>? = (data as? List<*>)?.map {
            val row = it as? Map<*, *> ?: return null
            PasskeyVault(
                row["id"] as? String ?: return null,
                row["name"] as? String ?: return null,
                row["verified"] == true,
            )
        }
    }
}

/** Who may write the vault now. Never two engines, or one would overwrite the
 * changes of the other. */
internal sealed interface PasskeyWriter {
    /** The app has a vault open, so only the app may save it. */
    class Launcher(val channel: MethodChannel) : PasskeyWriter

    /** No vault is open in the app. A new window may open and save one. */
    object Window : PasskeyWriter

    /** The app holds a vault but is locked, or runs twice. */
    object Nobody : PasskeyWriter
}

/** An activity that must not be closed while it saves a vault. */
internal interface PasskeySaver {
    val saving: Boolean
}

internal class NewPasskey(val caller: CallingAppInfo, val request: CreatePublicKeyCredentialRequest, val site: String)

@RequiresApi(34)
internal fun newPasskey(intent: Intent): NewPasskey? {
    val request = PendingIntentHandler.retrieveProviderCreateCredentialRequest(intent)
    val options = request?.callingRequest as? CreatePublicKeyCredentialRequest ?: return null
    // Sent after a password sign-in, without the user having asked for it.
    if (options.isConditional) return null
    val site = newPasskeySite(options.requestJson) ?: return null
    return NewPasskey(request.callingAppInfo, options, site)
}

/**
 * Creates one passkey in a vault that [channel] has open, and finishes the
 * activity. The site gets an answer only after the vault was saved.
 */
@RequiresApi(34)
internal class PasskeyCreation(
    private val activity: Activity,
    private val signal: CancellationSignal,
    private val channel: MethodChannel,
    private val passkey: NewPasskey,
    /** Whether the vaults were unlocked for this request. A vault that was open
     * already says nothing about who is there now. */
    private val unlockedNow: Boolean,
    /** Whether [channel] is the only writer. */
    private val mayWrite: () -> Boolean,
    /** Whether nobody else can have read the vault while it was saved. */
    private val undisturbed: () -> Boolean,
    private val saving: () -> Unit,
    private val noVault: () -> Unit,
) {
    private val app = activity.application as PopupApplication
    private val gone get() = activity.isFinishing || activity.isDestroyed

    fun start() = channel.ask(app.handler, "passkeyVaults", emptyMap(), 10_000) { data ->
        if (gone) return@ask
        val vaults = PasskeyVault.list(data)?.map { PasskeyVault(it.id, it.name, unlockedNow && it.verified) }
        if (vaults.isNullOrEmpty()) return@ask noVault()
        verifyPasskeyCaller(passkey.caller, passkey.site, passkey.request.clientDataHash, app.handler) { proof ->
            when {
                gone -> Unit
                proof == null -> fail(R.string.passkey_refused)
                // Unlocking one of them for this request was the user check.
                // Do not ask again unless another one is chosen.
                vaults.any { it.verified } -> choose(vaults) { vault ->
                    if (vault.verified) save(vault, proof) else verify { save(vault, proof) }
                }
                // Names of vaults are only for the owner of the phone.
                else -> verify { choose(vaults) { save(it, proof) } }
            }
        }
    }

    private fun verify(next: () -> Unit) = activity.verifyUser(passkey.site, null, signal) { check ->
        when {
            gone -> Unit
            check == UserCheck.VERIFIED -> next()
            check == UserCheck.UNAVAILABLE -> fail(R.string.passkey_screen_lock)
            else -> activity.finish()
        }
    }

    private fun choose(vaults: List<PasskeyVault>, next: (PasskeyVault) -> Unit) {
        vaults.singleOrNull()?.let { return next(it) }
        AlertDialog.Builder(ContextThemeWrapper(activity, android.R.style.Theme_DeviceDefault_DayNight))
            .setTitle(R.string.passkey_choose_database)
            .setItems(vaults.map { it.name }.toTypedArray()) { _, index -> if (!gone) next(vaults[index]) }
            .setOnCancelListener { activity.finish() }
            .show()
    }

    private fun save(vault: PasskeyVault, proof: PasskeyProof) {
        // Checking the caller and the user can take a while.
        if (!app.deviceUnlocked() || !mayWrite()) return fail(R.string.passkey_not_saved)
        val args = mutableMapOf<String, Any?>(
            "request" to passkey.request.requestJson,
            "site" to passkey.site,
            "vault" to vault.id,
        )
        when (proof) {
            is PasskeyProof.Browser -> args["createdAt"] = proof.origin
            is PasskeyProof.App -> {
                args["createdAt"] = proof.origin
                args["origin"] = proof.origin
            }
        }
        saving()
        val slow = Runnable { if (!gone) activity.explain(R.string.passkey_slow) }
        app.handler.postDelayed(slow, SLOW_MS)
        val stop = channel.ask(app.handler, "passkeyCreate", args, SAVE_MS) { data ->
            app.handler.removeCallbacks(slow)
            val result = data as? Map<*, *>
            val json = result?.get("response") as? String
            val error = result?.get("error")
            Log.i(TAG, if (json != null) "passkey created" else "passkey not created: $error")
            // The app may have read the vault before it was saved. Its next
            // save would then remove the passkey, so the site must not use it.
            val safe = undisturbed()
            app.endPasskeySave(activity)
            when {
                gone -> Unit
                json != null && safe -> {
                    val answer = Intent()
                    PendingIntentHandler.setCreateCredentialResponse(answer, CreatePublicKeyCredentialResponse(json))
                    activity.setResult(Activity.RESULT_OK, answer)
                    activity.finish()
                }
                error == "registered" -> refuse(CreatePublicKeyCredentialDomException(InvalidStateError()))
                // Browsers report it as NotAllowedError, like any refusal.
                error == "exists" -> refuse(CreateCredentialCancellationException())
                else -> fail(R.string.passkey_not_saved)
            }
        }
        app.beginPasskeySave(activity, channel, stop)
    }

    private fun refuse(error: CreateCredentialException) {
        val answer = Intent()
        PendingIntentHandler.setCreateCredentialException(answer, error)
        activity.setResult(Activity.RESULT_OK, answer)
        fail(R.string.passkey_exists)
    }

    private fun fail(message: Int) {
        activity.explain(message)
        activity.finish()
    }
}
