package design.codeux.authpass

import android.content.Intent
import android.os.Bundle
import android.os.CancellationSignal
import android.view.View
import android.view.WindowManager
import androidx.annotation.RequiresApi
import androidx.credentials.GetPublicKeyCredentialOption
import androidx.credentials.provider.BeginGetPublicKeyCredentialOption
import androidx.credentials.provider.PendingIntentHandler
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Unlocks a vault in its own engine for one passkey request. It either returns
 * the matching passkeys to Android's sheet, signs with one that was chosen
 * before the vault locked, or creates a new one.
 */
@RequiresApi(34)
class PasskeyUnlockActivity : MainActivity(), EngineKeeper, PasskeySaver {
    private val app get() = application as PopupApplication
    private val signal = CancellationSignal()
    private var completed: PasskeyGrant? = null
    // Two screens can ask at once, while one replaces the other.
    private val questions = ArrayDeque<MethodChannel.Result>()
    // Vaults opened in this window are current only until someone else saves.
    private var version = 0
    override var saving = false
        private set

    override fun createFlutterFragment(): FlutterFragment =
        FlutterFragment.NewEngineFragmentBuilder(PopupUnlockFragment::class.java)
            .initialRoute("/autofill")
            .shouldDelayFirstAndroidViewDraw(true)
            .shouldAutomaticallyHandleOnBackPressed(true)
            .build<PopupUnlockFragment>()

    override fun onCreate(savedInstanceState: Bundle?) {
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        super.onCreate(savedInstanceState)
        setResult(RESULT_CANCELED)
        if (savedInstanceState != null) return finish()
        app.passkeySession.track(this)
        version = app.vaultVersion
        window.decorView.importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
        window.decorView.importantForContentCapture = View.IMPORTANT_FOR_CONTENT_CAPTURE_NO_EXCLUDE_DESCENDANTS
    }

    override fun onNewIntent(intent: Intent) = finish()

    override fun transfer(engine: FlutterEngine): Boolean {
        // The handler captures this activity, the engine can outlive it.
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler(null)
        val grant = completed ?: return false
        completed = null
        if (!isFinishing || isChangingConfigurations || !app.deviceUnlocked()) return false
        return app.passkeySession.retain(engine, grant)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.popupChannel().setMethodCallHandler { call, result ->
            when (call.method) {
                "session" -> result.success("passkey")
                "open", "invalidate" -> result.success(null)
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method != "unlocked") return@setMethodCallHandler result.notImplemented()
            if (isFinishing || isDestroyed) return@setMethodCallHandler result.success(null)
            questions.add(result)
            if (questions.size == 1) answer(flutterEngine)
        }
    }

    private fun answer(engine: FlutterEngine) {
        // Replies with the site if there is nothing to offer for it.
        val missing = { site: String? ->
            questions.removeFirst().success(site)
            if (questions.isNotEmpty()) answer(engine)
        }
        when (intent.action) {
            PASSKEY_GET -> sign(engine, missing)
            PASSKEY_CREATE -> create(engine, missing)
            else -> offer(engine, missing)
        }
    }

    private fun create(engine: FlutterEngine, missing: (String?) -> Unit) {
        val passkey = newPasskey(intent) ?: return finish()
        PasskeyCreation(
            this, signal, engine.popupChannel(), passkey,
            mayWrite = ::onlyWriter,
            undisturbed = ::onlyWriter,
            saving = {
                saving = true
                // Another window that is open now must not save over this one.
                version = app.nextVaultVersion()
            },
            noVault = { missing("") },
        ).start()
    }

    private fun onlyWriter() = app.vaultVersion == version && app.passkeyWriter() === PasskeyWriter.Window

    // Closing the window would stop its engine in the middle of saving.
    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        @Suppress("DEPRECATION")
        if (!saving) super.onBackPressed()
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
            verifyPasskeyCaller(request.callingAppInfo, site, option.clientDataHash, app.handler) { proof ->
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

    private companion object {
        const val CHANNEL = "app.authpass/passkey"
    }
}
