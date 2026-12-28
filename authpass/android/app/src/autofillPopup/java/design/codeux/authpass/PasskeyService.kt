package design.codeux.authpass

import android.graphics.drawable.Icon
import android.os.CancellationSignal
import android.os.OutcomeReceiver
import android.util.Log
import androidx.annotation.RequiresApi
import androidx.credentials.exceptions.ClearCredentialException
import androidx.credentials.exceptions.CreateCredentialException
import androidx.credentials.exceptions.GetCredentialException
import androidx.credentials.provider.AuthenticationAction
import androidx.credentials.provider.BeginCreateCredentialRequest
import androidx.credentials.provider.BeginCreateCredentialResponse
import androidx.credentials.provider.BeginCreatePublicKeyCredentialRequest
import androidx.credentials.provider.BeginGetCredentialRequest
import androidx.credentials.provider.BeginGetCredentialResponse
import androidx.credentials.provider.BeginGetPublicKeyCredentialOption
import androidx.credentials.provider.CreateEntry
import androidx.credentials.provider.CredentialProviderService
import androidx.credentials.provider.ProviderClearCredentialStateRequest

/**
 * Offers saved passkeys to Android, and to save new ones. The rows appear only in Android's own
 * sheet. The caller learns nothing until the user chooses one, and is
 * verified before anything is signed.
 */
@RequiresApi(34)
class PasskeyService : CredentialProviderService() {
    override fun onBeginGetCredentialRequest(
        request: BeginGetCredentialRequest,
        cancellationSignal: CancellationSignal,
        callback: OutcomeReceiver<BeginGetCredentialResponse, GetCredentialException>,
    ) {
        val app = application as PopupApplication
        app.handler.post {
            fun reply(outcome: String, response: BeginGetCredentialResponse) {
                Log.i(TAG, "passkeys $outcome")
                if (!cancellationSignal.isCanceled) callback.onResult(response)
            }
            val option = request.beginGetCredentialOptions
                .filterIsInstance<BeginGetPublicKeyCredentialOption>().firstOrNull()
            if (option == null || passkeySite(option.requestJson) == null) {
                return@post reply("unsupported", BeginGetCredentialResponse())
            }
            fun unlock() = reply("unlock", BeginGetCredentialResponse(
                authenticationActions = listOf(
                    AuthenticationAction(getString(R.string.autofill_unlock), unlockPasskeys())
                )
            ))
            val channel = app.passkeyChannel() ?: return@post unlock()
            channel.passkeys(app.handler, option.requestJson, 1_500) { rows ->
                if (rows == null || app.passkeyChannel() !== channel) unlock()
                else reply(if (rows.isEmpty()) "none" else "offered", offerPasskeys(rows, option))
            }
        }
    }

    // The same row whether a vault is open or not. Which vaults can take the
    // passkey, and whether they already have one, stays private until the user
    // chose AuthPass and was verified.
    override fun onBeginCreateCredentialRequest(
        request: BeginCreateCredentialRequest,
        cancellationSignal: CancellationSignal,
        callback: OutcomeReceiver<BeginCreateCredentialResponse, CreateCredentialException>,
    ) {
        val offered = request is BeginCreatePublicKeyCredentialRequest && newPasskeySite(request.requestJson) != null
        Log.i(TAG, if (offered) "passkey creation offered" else "passkey creation unsupported")
        callback.onResult(BeginCreateCredentialResponse(
            createEntries = if (offered) listOf(
                CreateEntry.Builder(getString(R.string.app_name), createPasskey())
                    .setIcon(Icon.createWithResource(this, R.drawable.ic_logo))
                    .setAutoSelectAllowed(false)
                    .build()
            ) else emptyList()
        ))
    }

    override fun onClearCredentialStateRequest(
        request: ProviderClearCredentialStateRequest,
        cancellationSignal: CancellationSignal,
        callback: OutcomeReceiver<Void?, ClearCredentialException>,
    ) = callback.onResult(null)
}
