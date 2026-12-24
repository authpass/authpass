package design.codeux.authpass.passkey_probe

import android.app.Activity
import android.content.Intent
import android.hardware.biometrics.BiometricManager.Authenticators
import android.hardware.biometrics.BiometricPrompt
import android.os.Bundle
import android.os.CancellationSignal
import android.util.Log
import androidx.credentials.CreatePublicKeyCredentialRequest
import androidx.credentials.CreatePublicKeyCredentialResponse
import androidx.credentials.GetCredentialResponse
import androidx.credentials.GetPublicKeyCredentialOption
import androidx.credentials.PublicKeyCredential
import androidx.credentials.exceptions.CreateCredentialCancellationException
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.provider.CallingAppInfo
import androidx.credentials.provider.PendingIntentHandler

/** Verifies the caller and the user, then answers the request. */
class PasskeyActivity : Activity() {
    private val app get() = application as ProbeApplication
    private var started = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState != null) return finish()
    }

    /**
     * Asked in onCreate, the prompt was once cancelled by Android at once,
     * probably because the activity was not in front yet.
     */
    override fun onTopResumedActivityChanged(isTopResumedActivity: Boolean) {
        super.onTopResumedActivityChanged(isTopResumedActivity)
        if (!isTopResumedActivity || started || isFinishing) return
        started = true
        when (intent.action) {
            "get" -> sign()
            "create" -> create()
            "unlock" -> unlock()
            else -> finish()
        }
    }

    private fun sign() {
        val request = PendingIntentHandler.retrieveProviderGetCredentialRequest(intent)
        val option = request?.credentialOptions
            ?.filterIsInstance<GetPublicKeyCredentialOption>()?.firstOrNull()
        val id = intent.getStringExtra("id")
        val hash = option?.clientDataHash
        if (request == null || id == null || hash == null ||
            !isBrowser(request.callingAppInfo)) return fail()
        verifyUser("Sign in") {
            app.call(
                "sign",
                mapOf("request" to option.requestJson, "id" to id, "hash" to hash),
            ) { result ->
                val json = result.getOrNull() as? String ?: return@call fail()
                answer { PendingIntentHandler.setGetCredentialResponse(
                    it, GetCredentialResponse(PublicKeyCredential(json)),
                ) }
            }
        }
    }

    private fun create() {
        val request = PendingIntentHandler.retrieveProviderCreateCredentialRequest(intent)
        val options = request?.callingRequest as? CreatePublicKeyCredentialRequest
        if (request == null || options?.clientDataHash == null ||
            !isBrowser(request.callingAppInfo)) return fail()
        verifyUser("Create passkey") {
            app.call("create", mapOf("request" to options.requestJson)) { result ->
                val json = result.getOrNull() as? String ?: return@call fail()
                answer { PendingIntentHandler.setCreateCredentialResponse(
                    it, CreatePublicKeyCredentialResponse(json),
                ) }
            }
        }
    }

    private fun unlock() {
        val request = PendingIntentHandler.retrieveBeginGetCredentialRequest(intent)
            ?: return fail()
        verifyUser("Unlock") {
            app.locked = false
            app.matches(request) { response ->
                if (response == null) return@matches fail()
                answer { PendingIntentHandler.setBeginGetCredentialResponse(it, response) }
            }
        }
    }

    /** The prototype answers browsers only. Native apps need assetlinks.json. */
    private fun isBrowser(caller: CallingAppInfo): Boolean {
        // Throws for a caller that claims an origin without being listed.
        val origin = runCatching { caller.getOrigin(BROWSERS) }
            .onFailure { Log.w(TAG, "origin refused for ${caller.packageName}") }
            .getOrNull()
        Log.i(TAG, "caller ${caller.packageName}, origin $origin")
        return origin != null
    }

    private fun verifyUser(title: String, done: () -> Unit) {
        BiometricPrompt.Builder(this)
            .setTitle(title)
            .setAllowedAuthenticators(
                Authenticators.BIOMETRIC_STRONG or Authenticators.DEVICE_CREDENTIAL,
            )
            .build()
            .authenticate(CancellationSignal(), mainExecutor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(
                        result: BiometricPrompt.AuthenticationResult,
                    ) = done()

                    override fun onAuthenticationError(code: Int, text: CharSequence) {
                        Log.i(TAG, "user verification ended with $code")
                        fail()
                    }
                })
    }

    private fun answer(fill: (Intent) -> Unit) {
        setResult(RESULT_OK, Intent().also(fill))
        Log.i(TAG, "${intent.action} answered")
        finish()
    }

    private fun fail() {
        val data = Intent()
        if (intent.action == "create") {
            PendingIntentHandler.setCreateCredentialException(
                data, CreateCredentialCancellationException())
        } else {
            PendingIntentHandler.setGetCredentialException(
                data, GetCredentialCancellationException())
        }
        setResult(RESULT_OK, data)
        finish()
    }

    private companion object {
        /** Chrome's release certificate, as published in Google's own list. */
        const val BROWSERS = """{"apps":[{"type":"android","info":{
            "package_name":"com.android.chrome","signatures":[{"build":"release",
            "cert_fingerprint_sha256":"F0:FD:6C:5B:41:0F:25:CB:25:C3:B5:33:46:C8:97:2F:AE:30:F8:EE:74:11:DF:91:04:80:AD:6B:2D:60:DB:83"
            }]}}]}"""
    }
}
