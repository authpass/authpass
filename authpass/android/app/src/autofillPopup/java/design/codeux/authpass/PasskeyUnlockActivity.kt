package design.codeux.authpass

import android.content.Intent
import android.os.Bundle
import android.os.CancellationSignal
import androidx.annotation.RequiresApi
import androidx.credentials.GetPublicKeyCredentialOption
import androidx.credentials.provider.BeginGetPublicKeyCredentialOption
import androidx.credentials.provider.PendingIntentHandler
import io.flutter.embedding.engine.FlutterEngine

/**
 * Unlocks a vault in its own engine for one passkey request. It either returns
 * the matching passkeys to Android's sheet, signs with one that was chosen
 * before the vault locked, or creates a new one.
 */
@RequiresApi(34)
class PasskeyUnlockActivity : VaultUnlockActivity() {
    override val session = "passkey"
    private val signal = CancellationSignal()
    private var completed: PasskeyGrant? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) app.passkeySession.track(this)
    }

    override fun transfer(engine: FlutterEngine): Boolean {
        super.transfer(engine)
        val grant = completed ?: return false
        completed = null
        if (!isFinishing || isChangingConfigurations || !app.deviceUnlocked()) return false
        return app.passkeySession.retain(engine, grant)
    }

    override fun answer(engine: FlutterEngine, missing: (String?) -> Unit) {
        when (intent.action) {
            PASSKEY_GET -> sign(engine, missing)
            PASSKEY_CREATE -> create(engine, missing)
            else -> offer(engine, missing)
        }
    }

    private fun create(engine: FlutterEngine, missing: (String?) -> Unit) {
        val passkey = newPasskey(intent) ?: return finish()
        PasskeyCreation(
            this, signal, engine.popupChannel(), passkey, unlockedNow = true,
            mayWrite = ::onlyWriter,
            undisturbed = ::onlyWriter,
            saving = ::beginSaving,
            noVault = { missing("") },
        ).start()
    }

    private fun offer(engine: FlutterEngine, missing: (String?) -> Unit) {
        val request = PendingIntentHandler.retrieveBeginGetCredentialRequest(intent)
        val option = request?.beginGetCredentialOptions
            ?.filterIsInstance<BeginGetPublicKeyCredentialOption>()?.firstOrNull()
        val site = option?.let { passkeySite(it.requestJson) }
        if (option == null || site == null) return finish()
        engine.popupChannel().passkeys(app.handler, option.requestJson, 10_000) { rows ->
            if (isFinishing || isDestroyed) return@passkeys
            if (rows.isNullOrEmpty()) return@passkeys missing(site)
            // Without a known caller, the choice unlocks the vault again.
            val grant = request.callingAppInfo?.let {
                app.passkeySession.grant(it.packageName, site, rows)
            }
            val data = Intent()
            PendingIntentHandler.setBeginGetCredentialResponse(data, offerPasskeys(rows, option, grant))
            setResult(RESULT_OK, data)
            completed = grant
            app.passkeySession.expect(grant)
            finish()
        }
    }

    private fun sign(engine: FlutterEngine, missing: (String?) -> Unit) {
        val request = PendingIntentHandler.retrieveProviderGetCredentialRequest(intent)
        val option = request?.credentialOptions
            ?.filterIsInstance<GetPublicKeyCredentialOption>()?.firstOrNull()
        val id = intent.getStringExtra(PASSKEY_ID)
        val site = option?.let { passkeySite(it.requestJson) }
        if (option == null || id == null || site == null) return finish()
        val channel = engine.popupChannel()
        channel.passkeys(app.handler, option.requestJson, 10_000) { rows ->
            if (isFinishing || isDestroyed) return@passkeys
            val row = rows?.firstOrNull { it.id == id } ?: return@passkeys missing(site)
            verifyPasskeyCaller(request.callingAppInfo, site, option.clientDataHash, app) { proof ->
                if (isFinishing || isDestroyed) return@verifyPasskeyCaller
                if (proof == null) {
                    explain(R.string.passkey_refused)
                    return@verifyPasskeyCaller finish()
                }
                fun answer() = app.signPasskey(channel, option.requestJson, site, id, proof) { json ->
                    if (isFinishing || isDestroyed) return@signPasskey
                    if (json != null) returnPasskey(json) else explain(R.string.passkey_failed)
                    finish()
                }
                if (row.verified) return@verifyPasskeyCaller answer()
                verifyUser(site, row.username, signal) { check ->
                    if (isFinishing || isDestroyed) return@verifyUser
                    if (check == UserCheck.VERIFIED) return@verifyUser answer()
                    // A key file alone does not show who is there.
                    if (check == UserCheck.UNAVAILABLE) explain(R.string.passkey_screen_lock)
                    finish()
                }
            }
        }
    }

    override fun onDestroy() {
        signal.cancel()
        app.passkeySession.untrack(this)
        super.onDestroy()
    }
}
