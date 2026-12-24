package design.codeux.authpass.passkey_probe

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.CancellationSignal
import android.os.OutcomeReceiver
import android.util.Log
import androidx.credentials.exceptions.ClearCredentialException
import androidx.credentials.exceptions.CreateCredentialException
import androidx.credentials.exceptions.CreateCredentialUnknownException
import androidx.credentials.exceptions.GetCredentialException
import androidx.credentials.exceptions.GetCredentialUnknownException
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
import androidx.credentials.provider.PublicKeyCredentialEntry
import java.util.concurrent.atomic.AtomicInteger

private val requestCode = AtomicInteger()

/** Android adds the request to the intent, so it has to be mutable. */
fun Context.passkeyIntent(action: String, id: String? = null): PendingIntent =
    PendingIntent.getActivity(
        this,
        requestCode.incrementAndGet(),
        Intent(this, PasskeyActivity::class.java).setAction(action).putExtra("id", id),
        PendingIntent.FLAG_MUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

fun ProbeApplication.matches(
    request: BeginGetCredentialRequest,
    done: (BeginGetCredentialResponse?) -> Unit,
) {
    val option = request.beginGetCredentialOptions
        .filterIsInstance<BeginGetPublicKeyCredentialOption>()
        .firstOrNull() ?: return done(BeginGetCredentialResponse())
    call("matches", mapOf("request" to option.requestJson)) { result ->
        val rows = result.getOrNull() as? List<*> ?: return@call done(null)
        Log.i(TAG, "matches found ${rows.size}")
        done(
            BeginGetCredentialResponse(
                credentialEntries = rows.map {
                    val row = it as Map<*, *>
                    PublicKeyCredentialEntry(
                        this,
                        row["username"] as String,
                        passkeyIntent("get", row["id"] as String),
                        option,
                    )
                },
            )
        )
    }
}

class ProbeService : CredentialProviderService() {
    private val app get() = application as ProbeApplication

    override fun onBeginGetCredentialRequest(
        request: BeginGetCredentialRequest,
        cancellationSignal: CancellationSignal,
        callback: OutcomeReceiver<BeginGetCredentialResponse, GetCredentialException>,
    ) {
        Log.i(TAG, "begin get, caller ${request.callingAppInfo?.packageName}, locked ${app.locked}")
        if (app.locked) {
            return callback.onResult(
                BeginGetCredentialResponse(
                    authenticationActions = listOf(
                        AuthenticationAction("Unlock Passkey Probe", passkeyIntent("unlock")),
                    ),
                )
            )
        }
        app.matches(request) { response ->
            if (cancellationSignal.isCanceled) return@matches
            if (response == null) callback.onError(GetCredentialUnknownException())
            else callback.onResult(response)
        }
    }

    override fun onBeginCreateCredentialRequest(
        request: BeginCreateCredentialRequest,
        cancellationSignal: CancellationSignal,
        callback: OutcomeReceiver<BeginCreateCredentialResponse, CreateCredentialException>,
    ) {
        Log.i(TAG, "begin create, caller ${request.callingAppInfo?.packageName}")
        if (request !is BeginCreatePublicKeyCredentialRequest) {
            return callback.onError(CreateCredentialUnknownException())
        }
        callback.onResult(
            BeginCreateCredentialResponse(
                createEntries = listOf(
                    CreateEntry("Synthetic vault", passkeyIntent("create")),
                ),
            )
        )
    }

    override fun onClearCredentialStateRequest(
        request: ProviderClearCredentialStateRequest,
        cancellationSignal: CancellationSignal,
        callback: OutcomeReceiver<Void?, ClearCredentialException>,
    ) = callback.onResult(null)
}
