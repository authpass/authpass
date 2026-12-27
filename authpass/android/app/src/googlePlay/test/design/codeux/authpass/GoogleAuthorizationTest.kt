package design.codeux.authpass

import android.app.Activity
import android.app.Application
import android.app.PendingIntent
import android.content.Intent
import android.os.Bundle
import android.os.Looper
import com.google.android.gms.auth.api.identity.AuthorizationClient
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.AuthorizationRequest.Prompt
import com.google.android.gms.auth.api.identity.AuthorizationRequest.ResourceParameter
import com.google.android.gms.auth.api.identity.AuthorizationResult
import com.google.android.gms.auth.api.identity.ClearTokenRequest
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.api.ApiException
import com.google.android.gms.common.api.CommonStatusCodes
import com.google.android.gms.common.api.Status
import com.google.android.gms.tasks.Task
import com.google.android.gms.tasks.TaskCompletionSource
import com.google.android.gms.tasks.Tasks
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.ArgumentMatchers.any
import org.mockito.Mockito.mock
import org.mockito.Mockito.`when`
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** Only Google Play services are replaced. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class GoogleAuthorizationTest {
    private val client = mock(AuthorizationClient::class.java)
    private val authorization = GoogleAuthorization { client }
    private val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
    private val window = mock(ActivityPluginBinding::class.java)
    private val requests = mutableListOf<AuthorizationRequest>()

    /** Every answer, as each call must get exactly one. */
    private class Answers : MethodChannel.Result {
        val all = mutableListOf<Any?>()

        override fun success(result: Any?) {
            all += result
        }

        override fun error(code: String, message: String?, details: Any?) {
            all += "$code: $message"
        }

        override fun notImplemented() {
            all += "not implemented"
        }
    }

    @Before
    fun attach() {
        val engine = mock(FlutterPlugin.FlutterPluginBinding::class.java)
        `when`(engine.applicationContext).thenReturn(RuntimeEnvironment.getApplication())
        `when`(engine.binaryMessenger).thenReturn(mock(BinaryMessenger::class.java))
        `when`(window.activity).thenReturn(activity)
        authorization.onAttachedToEngine(engine)
        authorization.onAttachedToActivity(window)
    }

    private fun googleAnswers(answer: Task<AuthorizationResult>) {
        `when`(client.authorize(any())).thenAnswer {
            requests += it.getArgument<AuthorizationRequest>(0)
            answer
        }
    }

    private fun access(token: String?, files: String? = null) =
        mock(AuthorizationResult::class.java).also {
            `when`(it.accessToken).thenReturn(token)
            `when`(it.tokenResponseParams).thenReturn(
                Bundle().apply { files?.let { ids -> putString("picked_file_ids", ids) } }
            )
        }

    /** Google first wants to show a page. */
    private fun page() = mock(AuthorizationResult::class.java).also {
        val page = PendingIntent.getActivity(
            activity, 0, Intent("page"), PendingIntent.FLAG_IMMUTABLE
        )
        `when`(it.hasResolution()).thenReturn(true)
        `when`(it.pendingIntent).thenReturn(page)
    }

    private fun call(method: String, vararg arguments: Pair<String, String?>): Answers {
        val answers = Answers()
        authorization.onMethodCall(MethodCall(method, mapOf(*arguments)), answers)
        shadowOf(Looper.getMainLooper()).idle()
        return answers
    }

    private fun comeBack(data: Intent?) = authorization.onActivityResult(
        GoogleAuthorization.REQUEST_CODE,
        if (data == null) Activity.RESULT_CANCELED else Activity.RESULT_OK,
        data,
    )

    @Test
    fun choosingShowsThePageAndReturnsTheFiles() {
        googleAnswers(Tasks.forResult(page()))
        val answers = call("choose", "file" to null)
        assertTrue(answers.all.isEmpty())
        assertNotNull(shadowOf(activity).nextStartedActivityForResult)

        val chosen = access("token", "one,two")
        `when`(client.getAuthorizationResultFromIntent(any())).thenReturn(chosen)
        assertTrue(comeBack(Intent()))
        assertEquals(listOf(mapOf("token" to "token", "files" to "one,two")), answers.all)
        // Android can deliver it once more.
        assertTrue(comeBack(Intent()))
        assertEquals(1, answers.all.size)
    }

    @Test
    fun onlyAsksForChosenFiles() {
        googleAnswers(Tasks.forResult(page()))
        call("choose", "file" to "one")
        val request = requests.single()
        assertEquals(
            listOf("https://www.googleapis.com/auth/drive.file"),
            request.requestedScopes.map { it.scopeUri },
        )
        assertTrue(request.optOutIncludingGrantedScopes)
        assertEquals(Prompt.CONSENT or Prompt.SELECT_ACCOUNT, request.prompt)
        assertEquals("true", request.getResourceParameter(ResourceParameter.PICKER_OAUTH_TRIGGER))
        assertEquals("one", request.getResourceParameter(ResourceParameter.PICKER_FILE_IDS))
    }

    @Test
    fun signingInShowsNoFiles() {
        googleAnswers(Tasks.forResult(page()))
        call("signIn")
        val request = requests.single()
        assertNull(request.getResourceParameter(ResourceParameter.PICKER_OAUTH_TRIGGER))
        assertEquals(Prompt.SELECT_ACCOUNT, request.prompt)
    }

    @Test
    fun aWindowWhichIsGoneOpensNoPage() {
        val slow = TaskCompletionSource<AuthorizationResult>()
        googleAnswers(slow.task)
        val answers = call("choose", "file" to null)
        authorization.onDetachedFromActivity()
        assertTrue(answers.all.isEmpty())
        slow.setResult(page())
        shadowOf(Looper.getMainLooper()).idle()
        assertEquals(listOf("failed: There is no window."), answers.all)
        assertNull(shadowOf(activity).nextStartedActivityForResult)
    }

    @Test
    fun cancellingIsNoError() {
        googleAnswers(Tasks.forResult(page()))
        val back = call("choose", "file" to null)
        comeBack(null)
        assertEquals(listOf(null), back.all)

        `when`(client.getAuthorizationResultFromIntent(any()))
            .thenThrow(ApiException(Status(CommonStatusCodes.CANCELED)))
        val refused = call("choose", "file" to null)
        comeBack(Intent())
        assertEquals(listOf(null), refused.all)
    }

    @Test
    fun aSecondSignInEndsTheFirst() {
        googleAnswers(Tasks.forResult(page()))
        val first = call("signIn")
        val second = call("signIn")
        assertEquals(listOf(null), first.all)
        assertTrue(second.all.isEmpty())
    }

    @Test
    fun closingTheWindowEndsTheSignIn() {
        googleAnswers(Tasks.forResult(page()))
        val answers = call("signIn")
        // Turning the phone must not.
        authorization.onDetachedFromActivityForConfigChanges()
        authorization.onReattachedToActivityForConfigChanges(window)
        assertTrue(answers.all.isEmpty())
        authorization.onDetachedFromActivity()
        assertEquals(listOf(null), answers.all)
        val without = call("signIn")
        assertEquals(listOf("failed: There is no window."), without.all)
    }

    @Test
    fun leavesOtherResultsAlone() {
        assertFalse(authorization.onActivityResult(1, Activity.RESULT_OK, Intent()))
    }

    @Test
    fun aTokenNeedsNoWindow() {
        authorization.onDetachedFromActivity()
        googleAnswers(Tasks.forResult(access("token")))
        assertEquals(listOf("token"), call("token", "account" to "someone@example.com").all)
        val request = requests.single()
        assertEquals("someone@example.com", request.account!!.name)
        assertNull(request.getResourceParameter(ResourceParameter.PICKER_OAUTH_TRIGGER))
        assertEquals(listOf("token"), call("token", "account" to null).all)
        assertNull(requests.last().account)
    }

    @Test
    fun aTokenNeverShowsAPage() {
        googleAnswers(Tasks.forResult(page()))
        val answers = call("token", "account" to null)
        assertEquals(listOf("access_required: The user has to sign in."), answers.all)
        assertNull(shadowOf(activity).nextStartedActivityForResult)
    }

    @Test
    fun errorsOnlyHaveTheStatus() {
        googleAnswers(
            Tasks.forException(ApiException(Status(CommonStatusCodes.INTERNAL_ERROR, "secret")))
        )
        val expected = listOf<Any?>("failed: Google Play services: 8")
        assertEquals(expected, call("token", "account" to null).all)
        assertEquals(expected, call("choose", "file" to null).all)
    }

    @Test
    fun saysIfThereIsNoConnection() {
        for (status in listOf(CommonStatusCodes.NETWORK_ERROR, CommonStatusCodes.TIMEOUT)) {
            googleAnswers(Tasks.forException(ApiException(Status(status, "secret"))))
            val expected = listOf<Any?>("offline: There is no connection.")
            assertEquals(expected, call("token", "account" to null).all)
            assertEquals(expected, call("choose", "file" to null).all)
        }
    }

    @Test
    fun aRemovedAccountHasToSignInAgain() {
        for (status in listOf(
            CommonStatusCodes.SIGN_IN_REQUIRED,
            CommonStatusCodes.INVALID_ACCOUNT,
            CommonStatusCodes.RESOLUTION_REQUIRED,
        )) {
            googleAnswers(Tasks.forException(ApiException(Status(status))))
            assertEquals(
                listOf("access_required: The user has to sign in."),
                call("token", "account" to "someone@example.com").all,
            )
        }
    }

    @Test
    fun saysIfThereAreNoPlayServices() {
        val missing = Status(
            ConnectionResult(ConnectionResult.SERVICE_MISSING),
            "secret",
            CommonStatusCodes.API_NOT_CONNECTED,
        )
        googleAnswers(Tasks.forException(ApiException(missing)))
        assertEquals(
            listOf("unavailable: There are no Google Play services."),
            call("choose", "file" to null).all,
        )
    }

    @Test
    fun forgetsARefusedToken() {
        val cleared = mutableListOf<String>()
        `when`(client.clearToken(any())).thenAnswer {
            cleared += it.getArgument<ClearTokenRequest>(0).token
            Tasks.forResult<Void>(null)
        }
        assertEquals(listOf(null), call("clearToken", "token" to "old").all)
        assertEquals(listOf("old"), cleared)
    }
}
