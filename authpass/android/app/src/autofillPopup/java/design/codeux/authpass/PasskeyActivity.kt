package design.codeux.authpass

import android.app.Activity
import android.content.Intent
import android.hardware.biometrics.BiometricManager.Authenticators
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.view.Gravity
import android.widget.FrameLayout
import android.widget.ProgressBar
import android.widget.Toast
import android.window.OnBackInvokedCallback
import android.window.OnBackInvokedDispatcher
import androidx.annotation.RequiresApi
import androidx.credentials.GetCredentialResponse
import androidx.credentials.GetPublicKeyCredentialOption
import androidx.credentials.PublicKeyCredential
import androidx.credentials.provider.PendingIntentHandler
import androidx.credentials.provider.ProviderGetCredentialRequest
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

internal enum class UserCheck { VERIFIED, CANCELLED, UNAVAILABLE }

/** Asks for a fingerprint, face or the screen lock, for this request only. */
@RequiresApi(30)
internal fun Activity.verifyUser(title: String, account: String?, signal: CancellationSignal, done: (UserCheck) -> Unit) {
    var retried = false
    fun ask(): Unit = try {
        BiometricPrompt.Builder(this)
            .setTitle(title)
            .apply { if (account != null) setSubtitle(account) }
            .setAllowedAuthenticators(Authenticators.BIOMETRIC_STRONG or Authenticators.DEVICE_CREDENTIAL)
            .build()
            .authenticate(signal, mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) =
                    done(UserCheck.VERIFIED)

                override fun onAuthenticationError(code: Int, text: CharSequence) {
                    when (code) {
                        BiometricPrompt.BIOMETRIC_ERROR_NO_DEVICE_CREDENTIAL,
                        BiometricPrompt.BIOMETRIC_ERROR_NO_BIOMETRICS,
                        BiometricPrompt.BIOMETRIC_ERROR_HW_NOT_PRESENT,
                        BiometricPrompt.BIOMETRIC_ERROR_HW_UNAVAILABLE -> done(UserCheck.UNAVAILABLE)
                        // Android was once seen to cancel a prompt the moment
                        // it was requested, without any input by the user.
                        BiometricPrompt.BIOMETRIC_ERROR_CANCELED ->
                            if (!retried && !signal.isCanceled && !isFinishing) {
                                retried = true
                                window.decorView.postDelayed({
                                    if (!signal.isCanceled && !isFinishing && !isDestroyed && hasWindowFocus()) {
                                        ask()
                                    } else done(UserCheck.CANCELLED)
                                }, 300)
                            } else done(UserCheck.CANCELLED)
                        else -> done(UserCheck.CANCELLED)
                    }
                }
            })
    } catch (_: RuntimeException) {
        done(UserCheck.UNAVAILABLE)
    }
    ask()
}

@RequiresApi(34)
internal fun Activity.returnPasskey(json: String) {
    val data = Intent()
    PendingIntentHandler.setGetCredentialResponse(data, GetCredentialResponse(PublicKeyCredential(json)))
    setResult(Activity.RESULT_OK, data)
}

internal fun Activity.explain(message: Int) =
    Toast.makeText(applicationContext, message, Toast.LENGTH_LONG).show()

/** Until the result is called or the activity is gone. This wins over the callback of
 * Flutter. Android 12 has no such callbacks, see [MainActivity.blocksBack]. */
internal fun Activity.ignoreBack(): () -> Unit {
    if (Build.VERSION.SDK_INT < 33) return {}
    val ignore = OnBackInvokedCallback {}
    onBackInvokedDispatcher.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_OVERLAY, ignore)
    return { onBackInvokedDispatcher.unregisterOnBackInvokedCallback(ignore) }
}

/** Signs in with a chosen passkey if its vault is still open, or creates one in
 * a vault that is open in the app. */
@RequiresApi(34)
class PasskeyActivity : Activity(), VaultSaver {
    private val app get() = application as PopupApplication
    private val signal = CancellationSignal()
    private var started = false
    private var taken: FlutterEngine? = null
    override var saving = false
        private set

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setResult(RESULT_CANCELED)
        if (savedInstanceState != null) return finish()
        app.passkeySession.track(this)
    }

    // A prompt requested before the activity is in front may be cancelled.
    override fun onTopResumedActivityChanged(isTopResumedActivity: Boolean) {
        super.onTopResumedActivityChanged(isTopResumedActivity)
        if (!isTopResumedActivity || started || isFinishing) return
        started = true
        if (intent.action == PASSKEY_CREATE) create() else begin()
    }

    private fun create() {
        val passkey = newPasskey(intent) ?: return finish()
        val channel = when (val writer = app.vaultWriter(this)) {
            is VaultWriter.Launcher -> writer.channel
            VaultWriter.Window -> return unlock()
            VaultWriter.Nobody -> {
                explain(if (app.vaultSaving) R.string.passkey_slow else R.string.passkey_busy)
                return finish()
            }
        }
        PasskeyCreation(
            this, signal, channel, passkey, unlockedNow = false,
            mayWrite = { (app.vaultWriter(this) as? VaultWriter.Launcher)?.channel === channel },
            // The app itself saved it, even if it was locked meanwhile.
            undisturbed = { true },
            saving = {
                saving = true
                // The vault is saved either way. The site should learn of it.
                ignoreBack()
                // Uploading can take a while, and nothing else is on screen.
                setContentView(FrameLayout(this).apply {
                    addView(ProgressBar(context), FrameLayout.LayoutParams(-2, -2, Gravity.CENTER))
                })
            },
            noVault = {
                explain(R.string.passkey_no_database)
                finish()
            },
        ).start()
    }

    private fun begin(tries: Int = 0) {
        if (isFinishing || isDestroyed) return
        val request = PendingIntentHandler.retrieveProviderGetCredentialRequest(intent) ?: return finish()
        val option = request.credentialOptions.filterIsInstance<GetPublicKeyCredentialOption>().firstOrNull()
        val id = intent.getStringExtra(PASSKEY_ID)
        val site = option?.let { passkeySite(it.requestJson) }
        if (option == null || id == null || site == null) return finish()
        val caller = request.callingAppInfo.packageName
        val token = intent.getStringExtra(PASSKEY_GRANT)
        // Android can close the unlock window later than the user chooses.
        if (tries < 20 && app.passkeySession.expects(token, caller, site)) {
            app.handler.postDelayed({ begin(tries + 1) }, 100)
            return
        }
        val session = app.passkeySession.take(token, caller, site)
        val channel = if (session != null) {
            taken = session.first
            session.first.popupChannel()
        } else app.passkeyChannel() ?: return unlock()
        verifyPasskeyCaller(request.callingAppInfo, site, option.clientDataHash, app) { proof ->
            if (isFinishing || isDestroyed) return@verifyPasskeyCaller
            if (proof == null) return@verifyPasskeyCaller refused()
            // Unlocking the vault for this request was the user check.
            if (session?.second?.verified(id) == true) {
                return@verifyPasskeyCaller sign(channel, option.requestJson, site, id, proof)
            }
            verifyUser(site, intent.getStringExtra(PASSKEY_ACCOUNT), signal) { check ->
                when {
                    isFinishing || isDestroyed -> Unit
                    check == UserCheck.CANCELLED -> finish()
                    // Without a screen lock, the vault's password has to do.
                    check == UserCheck.UNAVAILABLE -> unlock()
                    session == null && app.passkeyChannel() !== channel -> unlock()
                    else -> sign(channel, option.requestJson, site, id, proof)
                }
            }
        }
    }

    private fun sign(channel: MethodChannel, request: String, site: String, id: String, proof: PasskeyProof) {
        app.signPasskey(channel, request, site, id, proof) { json ->
            if (isFinishing || isDestroyed) return@signPasskey
            if (json != null) returnPasskey(json) else explain(R.string.passkey_failed)
            finish()
        }
    }

    private fun refused() {
        explain(R.string.passkey_refused)
        finish()
    }

    private fun unlock() {
        startActivity(Intent(intent).setClass(this, PasskeyUnlockActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_FORWARD_RESULT))
        finish()
    }

    override fun onDestroy() {
        signal.cancel()
        app.passkeySession.untrack(this)
        taken?.let(app.passkeySession::finish)
        taken = null
        super.onDestroy()
    }
}
