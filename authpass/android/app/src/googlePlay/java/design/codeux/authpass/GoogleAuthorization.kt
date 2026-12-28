package design.codeux.authpass

import android.accounts.Account
import android.content.Context
import android.content.Intent
import android.content.IntentSender
import com.google.android.gms.auth.api.identity.AuthorizationClient
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.AuthorizationRequest.Prompt
import com.google.android.gms.auth.api.identity.AuthorizationRequest.ResourceParameter
import com.google.android.gms.auth.api.identity.AuthorizationResult
import com.google.android.gms.auth.api.identity.ClearTokenRequest
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.api.ApiException
import com.google.android.gms.common.api.CommonStatusCodes
import com.google.android.gms.common.api.Scope
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

/**
 * Lets the user choose vaults in Google Drive with Google Play services, which
 * also hands out the tokens afterwards. AuthPass gets access to nothing else.
 *
 * Android's counterpart to a sign-in in the browser. See
 * https://developers.google.com/workspace/drive/picker/guides/desktop-mobile-picker
 *
 * Errors only have a status, never an account, a token or a file.
 *
 * F-Droid builds have an empty version of this class.
 */
class GoogleAuthorization(
    private val clients: (Context) -> AuthorizationClient = Identity::getAuthorizationClient,
) : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler,
    PluginRegistry.ActivityResultListener {

    private lateinit var context: Context
    private var channel: MethodChannel? = null
    private var activity: ActivityPluginBinding? = null

    /** Waits for the user to come back from the pages of Google. */
    private var pending: MethodChannel.Result? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, CHANNEL).also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "choose" -> ask(
                request {
                    setPrompt(Prompt.CONSENT or Prompt.SELECT_ACCOUNT)
                    addResourceParameter(ResourceParameter.PICKER_OAUTH_TRIGGER, "true")
                    call.argument<String>("file")?.let {
                        addResourceParameter(ResourceParameter.PICKER_FILE_IDS, it)
                    }
                },
                result,
            )
            // Google only knows CONSENT together with the parameters above.
            "signIn" -> ask(request { setPrompt(Prompt.SELECT_ACCOUNT) }, result)
            "token" -> token(call.argument("account"), result)
            "clearToken" -> clearToken(call.argument("token"), result)
            else -> result.notImplemented()
        }
    }

    private fun request(options: AuthorizationRequest.Builder.() -> Unit) =
        AuthorizationRequest.builder()
            .setRequestedScopes(listOf(Scope(DRIVE_FILE)))
            // Versions before 2.0.0 asked for all files. Leave that out.
            .setOptOutIncludingGrantedScopes(true)
            .apply(options)
            .build()

    /** Shows the pages of Google. Answers with null if the user cancelled. */
    private fun ask(request: AuthorizationRequest, result: MethodChannel.Result) {
        val activity = activity?.activity
            ?: return result.error(ERROR_FAILED, "There is no window.", null)
        clients(activity).authorize(request)
            .addOnSuccessListener { answer ->
                val page = answer.pendingIntent
                if (page == null) {
                    result.success(answer.toMap())
                } else {
                    open(page.intentSender, result)
                }
            }
            .addOnFailureListener { result.fail(it) }
    }

    private fun open(page: IntentSender, result: MethodChannel.Result) {
        // Google Play services took a moment. The window can be gone by now, and
        // nothing would ever come back to it.
        val activity = activity?.activity
            ?: return result.error(ERROR_FAILED, "There is no window.", null)
        finish()
        pending = result
        try {
            activity.startIntentSenderForResult(page, REQUEST_CODE, null, 0, 0, 0, null)
        } catch (e: IntentSender.SendIntentException) {
            pending = null
            result.error(ERROR_FAILED, "The page did not open.", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_CODE) {
            return false
        }
        // Null if Android closed AuthPass in the meantime. Nobody waits then.
        val result = pending ?: return true
        pending = null
        if (data == null) {
            result.success(null)
            return true
        }
        try {
            result.success(clients(context).getAuthorizationResultFromIntent(data).toMap())
        } catch (e: ApiException) {
            if (e.statusCode == CommonStatusCodes.CANCELED) {
                result.success(null)
            } else {
                result.fail(e)
            }
        }
        return true
    }

    /** Never shows anything, so it also works without a window. */
    private fun token(account: String?, result: MethodChannel.Result) {
        val request = request {
            account?.let { setAccount(Account(it, GOOGLE_ACCOUNT)) }
        }
        clients(context).authorize(request)
            .addOnSuccessListener { answer ->
                val token = answer.accessToken
                if (answer.hasResolution() || token == null) {
                    result.error(ERROR_ACCESS_REQUIRED, "The user has to sign in.", null)
                } else {
                    result.success(token)
                }
            }
            .addOnFailureListener { result.fail(it) }
    }

    /** Play services keeps tokens for an hour, even if Google refuses them. */
    private fun clearToken(token: String?, result: MethodChannel.Result) {
        if (token == null) {
            return result.success(null)
        }
        clients(context).clearToken(ClearTokenRequest.builder().setToken(token).build())
            .addOnSuccessListener { result.success(null) }
            .addOnFailureListener { result.fail(it) }
    }

    /** Null without a token, for example because the user refused. */
    private fun AuthorizationResult.toMap(): Map<String, String?>? = accessToken?.let {
        mapOf("token" to it, "files" to tokenResponseParams?.getString("picked_file_ids"))
    }

    private fun MethodChannel.Result.fail(e: Exception) {
        val status = (e as? ApiException)?.statusCode
        when {
            status in SIGN_IN_AGAIN ->
                error(ERROR_ACCESS_REQUIRED, "The user has to sign in.", null)
            status in OFFLINE ->
                error(ERROR_OFFLINE, "There is no connection.", null)
            (e as? ApiException)?.status?.connectionResult?.errorCode in UNAVAILABLE ->
                error(ERROR_UNAVAILABLE, "There are no Google Play services.", null)
            else ->
                error(ERROR_FAILED, "Google Play services: ${status ?: e.javaClass.simpleName}", null)
        }
    }

    /** Ends a sign-in nobody can finish any more. */
    private fun finish() {
        val result = pending
        pending = null
        result?.success(null)
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding
        binding.addActivityResultListener(this)
    }

    override fun onDetachedFromActivity() {
        onDetachedFromActivityForConfigChanges()
        finish()
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivityForConfigChanges() {
        activity?.removeActivityResultListener(this)
        activity = null
    }

    companion object {
        const val CHANNEL = "app.authpass/google_authorization"
        const val ERROR_ACCESS_REQUIRED = "access_required"
        const val ERROR_UNAVAILABLE = "unavailable"
        const val ERROR_OFFLINE = "offline"
        const val ERROR_FAILED = "failed"
        const val REQUEST_CODE = 0x6472
        private const val DRIVE_FILE = "https://www.googleapis.com/auth/drive.file"
        private const val GOOGLE_ACCOUNT = "com.google"

        /** For example because the account is no longer on the device. */
        private val SIGN_IN_AGAIN = setOf(
            CommonStatusCodes.SIGN_IN_REQUIRED,
            CommonStatusCodes.INVALID_ACCOUNT,
            CommonStatusCodes.RESOLUTION_REQUIRED,
        )

        private val OFFLINE = setOf(
            CommonStatusCodes.NETWORK_ERROR,
            CommonStatusCodes.TIMEOUT,
        )

        private val UNAVAILABLE = setOf(
            ConnectionResult.SERVICE_MISSING,
            ConnectionResult.SERVICE_VERSION_UPDATE_REQUIRED,
            ConnectionResult.SERVICE_DISABLED,
            ConnectionResult.SERVICE_INVALID,
        )

        @JvmStatic
        fun addTo(engine: FlutterEngine) {
            if (!engine.plugins.has(GoogleAuthorization::class.java)) {
                engine.plugins.add(GoogleAuthorization())
            }
        }
    }
}
