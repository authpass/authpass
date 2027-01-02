package design.codeux.authpass

import android.app.ActivityManager
import android.app.AlertDialog
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Intent
import android.content.pm.ActivityInfo
import android.hardware.biometrics.BiometricPrompt
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Looper
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.EditText
import android.widget.TextView
import android.window.OnBackInvokedCallback
import design.codeux.autofill_service.WebDomain
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.nio.ByteBuffer
import java.util.concurrent.Executor
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito.`when`
import org.mockito.Mockito.mock
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.android.controller.ActivityController
import org.robolectric.annotation.Config
import org.robolectric.annotation.Implementation
import org.robolectric.annotation.Implements
import org.robolectric.shadow.api.Shadow
import org.robolectric.shadows.ShadowAlertDialog
import org.robolectric.shadows.ShadowAppTask
import org.robolectric.shadows.ShadowLog
import org.robolectric.util.ReflectionHelpers

private const val APP = "app.fixture"
private const val SECRET = "synthetic"
private const val NAME = "someone"

/** Android can deliver the result after the window has gone away. */
@Implements(BiometricPrompt::class)
class RecoveryPrompt {
    companion object {
        var pending: BiometricPrompt.AuthenticationCallback? = null
    }

    @Implementation
    fun authenticate(signal: CancellationSignal, executor: Executor, callback: BiometricPrompt.AuthenticationCallback) {
        assertFalse(signal.isCanceled)
        assertNull(pending)
        pending = callback
    }
}

/** A typed login is stored, given up by the user, or reported as lost. Uses the
 * real window with Dart and the system authentication prompt replaced. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [31, 34], application = PopupApplication::class, shadows = [RecoveryPrompt::class])
class PendingSavesTest {
    private val app get() = RuntimeEnvironment.getApplication() as PopupApplication
    private val dart = Dart()
    private val engine = mock(FlutterEngine::class.java).also {
        val executor = mock(DartExecutor::class.java)
        `when`(executor.binaryMessenger).thenReturn(dart)
        `when`(it.dartExecutor).thenReturn(executor)
    }

    /** Keeps what the app asks until the test answers. */
    private class Dart : BinaryMessenger {
        class Call(val method: String, val arguments: Map<*, *>?, val reply: BinaryMessenger.BinaryReply)

        val calls = mutableListOf<Call>()

        /** What it is told without an answer, and for which save. */
        val told = mutableListOf<Pair<String, Any?>>()

        /** What the app's own lock asks for to go away. */
        var lock: Any? = null
        private var handler: BinaryMessenger.BinaryMessageHandler? = null

        override fun send(channel: String, message: ByteBuffer?) = send(channel, message, null)
        override fun send(channel: String, message: ByteBuffer?, callback: BinaryMessenger.BinaryReply?) {
            message!!.rewind()
            val call = StandardMethodCodec.INSTANCE.decodeMethodCall(message)
            if (call.method == "autoLock") lock = call.arguments
            if (call.method in listOf("editLogin", "forgetLogin")) {
                assertNull(callback)
                told += call.method to (call.arguments as Map<*, *>)["save"]
            }
            if (call.method.startsWith("login")) {
                calls += Call(call.method, call.arguments as? Map<*, *>, callback!!)
            }
        }

        override fun setMessageHandler(channel: String, handler: BinaryMessenger.BinaryMessageHandler?) {
            if (channel == "app.authpass/popup/v1") this.handler = handler
        }

        fun tell(method: String, arguments: Any?): Any? {
            val message = StandardMethodCodec.INSTANCE.encodeMethodCall(MethodCall(method, arguments))
            message.rewind()
            var answer: Any? = null
            handler!!.onMessage(message) {
                it!!.rewind()
                answer = StandardMethodCodec.INSTANCE.decodeEnvelope(it)
            }
            return answer
        }

        /** Answers the only open question, which must be [method]. */
        fun answer(method: String, outcome: String?, vararg more: Pair<String, Any>): Map<*, *>? {
            val call = calls.single()
            assertEquals(method, call.method)
            calls.clear()
            val value = outcome?.let { mapOf("outcome" to it, *more) }
            val envelope = StandardMethodCodec.INSTANCE.encodeSuccessEnvelope(value)
            envelope.rewind()
            call.reply.reply(envelope)
            return call.arguments
        }
    }

    private fun openVault(visible: Boolean = true, clear: Boolean = true) {
        app.launcher(engine, Robolectric.buildActivity(MainActivity::class.java).get())
        app.foreground(engine, visible)
        dart.tell("open", true)
        if (clear) dart.calls.clear()
    }

    private fun typed(username: String? = NAME, site: WebDomain? = null) =
        TypedLogin(if (site == null) APP else "com.android.chrome", site, username, SECRET)

    private fun request(input: SaveInput = typed()): PendingSave = app.saves.add { input }.also { it.start() }

    private fun window(token: String): ActivityController<SaveActivity> {
        // Robolectric doesn't read enableOnBackInvokedCallback from the manifest.
        if (Build.VERSION.SDK_INT >= 33) {
            ReflectionHelpers.callInstanceMethod<Unit>(app.applicationInfo, "setEnableOnBackInvokedCallback",
                ReflectionHelpers.ClassParameter.from(Boolean::class.javaPrimitiveType, true))
        }
        return Robolectric.buildActivity(
            SaveActivity::class.java, Intent().setData(Uri.fromParts("authpass-save", token, null)))
    }

    private fun open(save: PendingSave) = window(save.token).setup()

    private val personal = mapOf("id" to "1", "name" to "Personal")
    private val work = mapOf("id" to "2", "name" to "Work")

    private fun isNew(vararg vaults: Map<String, String> = arrayOf(personal)) =
        dart.answer("loginCheck", "new", "vaults" to vaults.toList())

    private fun texts(view: View): List<TextView> = when (view) {
        is TextView -> listOf(view)
        is ViewGroup -> (0 until view.childCount).flatMap { texts(view.getChildAt(it)) }
        else -> emptyList()
    }

    private fun views(window: ActivityController<SaveActivity>) =
        texts(window.get().findViewById(android.R.id.content))

    private fun shows(window: ActivityController<SaveActivity>, text: Int) = shows(window, app.getString(text))
    private fun shows(window: ActivityController<SaveActivity>, text: String) =
        views(window).any { it.text.toString() == text }

    private fun click(window: ActivityController<SaveActivity>, text: String) =
        views(window).single { it.text.toString() == text }.performClick()
    private fun click(window: ActivityController<SaveActivity>, text: Int) = click(window, app.getString(text))

    private fun idle(seconds: Long) = shadowOf(Looper.getMainLooper()).idleFor(seconds, TimeUnit.SECONDS)

    /** Whether the app would report a login, and as saved or not. */
    private fun reports() = app.saves.lost().map { it.saved }

    private fun gone(save: PendingSave) {
        assertNull(save.login)
        assertNull(app.saves.find(save.token))
    }

    // The switch

    @Test
    fun remembersWhetherSomebodyChose() {
        openVault()
        assertNull(dart.tell("offerSave", null))
        assertFalse(app.offerSave)
        for (on in listOf(false, true)) {
            assertEquals(true, dart.tell("setOfferSave", on))
            assertEquals(on, dart.tell("offerSave", null))
            assertEquals(on, app.offerSave)
        }
        assertFalse(app.previews || app.inline)
        app.sendBroadcast(Intent(Intent.ACTION_SCREEN_OFF))
        idle(1)
        assertEquals(false, dart.tell("setOfferSave", false))
        assertTrue(app.offerSave)
    }

    @Test
    fun followsTheSettingForScreenshots() {
        fun protected() =
            open(request()).get().window.attributes.flags and WindowManager.LayoutParams.FLAG_SECURE != 0
        openVault()
        assertTrue(protected())
        dart.tell("allowScreenshots", true)
        assertFalse(protected())
        // The setting is from AuthPass itself, so the lock doesn't matter.
        app.sendBroadcast(Intent(Intent.ACTION_SCREEN_OFF))
        idle(1)
        dart.tell("allowScreenshots", false)
        assertTrue(protected())
    }

    @Test
    fun remembersOnlyTheTimeWhichWasChosen() {
        openVault()
        val stored = app.getSharedPreferences("vault_timeouts", 0)
        assertEquals(true, dart.tell("setTimeouts", mapOf("idle" to 900, "reuse" to -1)))
        assertEquals(LockPolicy(900, -1), app.lockPolicy)
        assertEquals(900, stored.getInt("idle", 0))
        assertFalse(stored.contains("reuse"))
        assertEquals(true, dart.tell("setTimeouts", mapOf("idle" to 900, "reuse" to 30)))
        assertEquals(30, stored.getInt("reuse", 0))
        assertEquals(true, dart.tell("setTimeouts", mapOf("idle" to 900, "reuse" to -1)))
        assertEquals(-1, stored.getInt("reuse", 0))
    }

    // The way to "Saved"

    @Test
    fun savesWithoutAQuestion() {
        openVault()
        val save = request()
        // Before there is any window.
        val check = isNew()!!
        assertEquals(listOf(APP, NAME, SECRET), listOf("requester", "username", "password").map(check::get))
        val window = open(save)
        assertTrue(shows(window, R.string.save_saving))
        assertEquals("1", dart.answer("loginSave", "saved")!!["vault"])
        assertTrue(shows(window, "Saved to Personal"))
        assertFalse(app.vaultSaving)
        assertNull(save.login)
        assertEquals(emptyList<Boolean>(), reports())
        assertFalse(window.get().isFinishing)
        idle(6)
        assertTrue(window.get().isFinishing)
        window.pause().stop().destroy()
        gone(save)
        assertEquals(0, markers().size)
    }

    private fun markers() = app.getSharedPreferences("pending_saves", 0).all

    @Test
    fun sendsTheWebsite() {
        openVault()
        val save = request(typed(site = WebDomain("https", "shop.example.net")))
        val check = isNew()!!
        assertEquals(true, check["trustedBrowser"])
        assertEquals(true, check["webTargetsCovered"])
        assertNull(check["appName"])
        assertTrue(shows(open(save), "shop.example.net"))
    }

    @Test
    fun asksForAMissingUsername() {
        openVault()
        val save = request(typed(username = null))
        isNew()
        val window = open(save)
        assertTrue(shows(window, R.string.save_no_username))
        val input = views(window).filterIsInstance<EditText>().single()
        assertFalse(views(window).single { it.text == app.getString(R.string.save_store) }.isEnabled)
        input.setText(NAME)
        click(window, R.string.save_store)
        // This account can be in the vault already.
        assertEquals(NAME, isNew()!!["username"])
        assertEquals(NAME, dart.answer("loginSave", "saved")!!["username"])
    }

    @Test
    fun savesWithoutAUsernameIfTheUserSaysSo() {
        openVault()
        val save = request(typed(username = null))
        isNew()
        val window = open(save)
        click(window, R.string.save_without)
        isNew()
        assertNull(dart.answer("loginSave", "saved")!!["username"])
    }

    /** An earlier login was saved without one, but this can be another account. */
    @Test
    fun asksForTheUsernameEvenIfALoginWithoutOneIsKnown() {
        openVault()
        for (outcome in listOf("known", "same")) {
            val window = open(request(typed(username = null)))
            dart.answer("loginCheck", outcome, "message" to "reason")
            assertTrue(shows(window, R.string.save_no_username))
            click(window, R.string.save_without)
            dart.answer("loginCheck", outcome, "message" to "reason")
            assertTrue(shows(window, "reason"))
            back(window)
        }
    }

    @Test
    fun asksIfASecondVaultWasOpenedMeanwhile() {
        openVault()
        val window = open(request(typed(username = null)))
        isNew()
        click(window, R.string.save_without)
        isNew(personal, work)
        assertTrue(shows(window, R.string.save_vault))
        assertEquals(0, dart.calls.size)
    }

    @Test
    fun asksIfAnotherVaultOnlyCantBeWrittenNow() {
        openVault()
        val window = open(request())
        dart.answer("loginCheck", "new", "vaults" to listOf(personal), "others" to true)
        assertTrue(shows(window, R.string.save_vault))
        click(window, "Personal")
        assertEquals("1", dart.answer("loginSave", "saved")!!["vault"])
        assertTrue(shows(window, "Saved to Personal"))
    }

    @Test
    fun asksForTheVault() {
        openVault()
        val save = request()
        isNew(personal, work)
        val window = open(save)
        assertTrue(shows(window, R.string.save_vault))
        click(window, "Work")
        assertEquals("2", dart.answer("loginSave", "failed", "message" to "reason")!!["vault"])
        assertTrue(shows(window, "reason"))
        // The same one again.
        click(window, R.string.save_retry)
        isNew(personal, work)
        assertEquals("2", dart.answer("loginSave", "failed")!!["vault"])
        click(window, R.string.save_other_vault)
        isNew(personal, work)
        click(window, "Personal")
        assertEquals("1", dart.answer("loginSave", "saved")!!["vault"])
        assertTrue(shows(window, "Saved to Personal"))
    }

    /** For example because somebody edits an entry there. */
    @Test
    fun neverSavesToAnotherVaultThanTheChosenOne() {
        openVault()
        val window = open(request())
        isNew(personal, work)
        click(window, "Work")
        dart.answer("loginSave", "failed")
        click(window, R.string.save_retry)
        isNew(personal)
        assertEquals(0, dart.calls.size)
        assertTrue(shows(window, R.string.save_vault))
    }

    /** Nobody was asked, but it may be there after all. */
    @Test
    fun aSecondTryNeverSavesToAnotherVaultWithoutAsking() {
        openVault()
        val window = open(request())
        isNew()
        dart.answer("loginSave", "failed")
        click(window, R.string.save_retry)
        isNew(work)
        assertEquals(0, dart.calls.size)
        assertTrue(shows(window, R.string.save_vault))
    }

    @Test
    fun anotherVaultAsksEvenIfOnlyOneIsLeft() {
        openVault()
        val window = open(request())
        isNew(personal, work)
        click(window, "Work")
        dart.answer("loginSave", "failed")
        click(window, R.string.save_other_vault)
        isNew(work)
        assertEquals(0, dart.calls.size)
        assertTrue(shows(window, R.string.save_vault))
    }

    // Problems

    @Test
    fun aFailedSaveKeepsThePassword() {
        openVault()
        val save = request()
        isNew()
        val window = open(save)
        dart.answer("loginSave", "failed", "message" to "reason")
        assertTrue(shows(window, R.string.save_failed))
        assertTrue(shows(window, "reason"))
        assertFalse(shows(window, R.string.save_other_vault))
        click(window, R.string.save_copy)
        val clip = app.getSystemService(ClipboardManager::class.java).primaryClip!!
        assertEquals(SECRET, clip.getItemAt(0).text)
        assertTrue(clip.description.extras.getBoolean(ClipDescription.EXTRA_IS_SENSITIVE))
        click(window, R.string.save_discard)
        confirmDiscard()
        assertTrue(window.get().isFinishing)
        gone(save)
        assertEquals(emptyList<Boolean>(), reports())
    }

    private fun confirmDiscard() {
        ShadowAlertDialog.getLatestAlertDialog().getButton(AlertDialog.BUTTON_POSITIVE).performClick()
        idle(0)
    }

    private fun prompt(window: ActivityController<SaveActivity>): BiometricPrompt.AuthenticationCallback {
        click(window, R.string.save_copy)
        assertNull(app.getSystemService(ClipboardManager::class.java).primaryClip)
        return checkNotNull(RecoveryPrompt.pending).also { RecoveryPrompt.pending = null }
    }

    private fun BiometricPrompt.AuthenticationCallback.verify() =
        onAuthenticationSucceeded(mock(BiometricPrompt.AuthenticationResult::class.java))

    @Test
    fun aFailedSaveSurvivesLockCancellationAndAnotherAttempt() {
        openVault()
        val save = request()
        isNew()
        val window = open(save)
        dart.answer("loginSave", "failed")
        idle(600)
        assertFalse(window.get().isFinishing)
        prompt(window).onAuthenticationError(BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED, "")
        assertEquals(SECRET, save.login!!.password)
        back(window)
        ShadowAlertDialog.getLatestAlertDialog().getButton(AlertDialog.BUTTON_NEGATIVE).performClick()
        idle(0)
        assertEquals(SECRET, save.login!!.password)
        val check = prompt(window)
        check.verify()
        val clipboard = app.getSystemService(ClipboardManager::class.java)
        assertEquals(SECRET, clipboard.primaryClip!!.getItemAt(0).text)
        assertTrue(clipboard.primaryClip!!.description.extras.getBoolean(ClipDescription.EXTRA_IS_SENSITIVE))
        clipboard.clearPrimaryClip()
        check.verify()
        assertNull(clipboard.primaryClip)
        assertEquals(SECRET, save.login!!.password)
    }

    @Test
    fun noDeviceCredentialLeavesTheLoginForVaultUnlock() {
        val save = request()
        val window = open(save)
        prompt(window).onAuthenticationError(BiometricPrompt.BIOMETRIC_ERROR_NO_DEVICE_CREDENTIAL, "")
        assertTrue(views(window).single { it.text == app.getString(R.string.save_copy_unavailable) }.isShown)
        assertEquals(SECRET, save.login!!.password)
        assertNull(app.getSystemService(ClipboardManager::class.java).primaryClip)
        openVault()
        click(window, R.string.save_unlock)
        assertEquals(SECRET, isNew()!!["password"])
        assertEquals(SECRET, dart.answer("loginSave", "saved")!!["password"])
        assertNull(save.login)
    }

    @Test
    fun verificationCannotFollowTheLoginIntoAnotherWindowOrPastASave() {
        val save = request()
        val window = open(save)
        val check = prompt(window)
        window.pause().stop().destroy()
        val again = open(save)
        check.verify()
        val late = prompt(again)
        openVault()
        click(again, R.string.save_unlock)
        isNew()
        assertEquals(SECRET, dart.answer("loginSave", "saved")!!["password"])
        late.verify()
        assertNull(save.login)
        assertNull(app.getSystemService(ClipboardManager::class.java).primaryClip)
    }

    @Test
    fun aLateVerificationCannotCopyAfterLockPauseOrDiscard() {
        val save = request()
        val window = open(save)
        val first = prompt(window)
        app.sendBroadcast(Intent(Intent.ACTION_SCREEN_OFF))
        idle(1)
        first.verify()
        val second = prompt(window)
        window.pause().stop().start().resume()
        second.verify()
        val last = prompt(window)
        back(window)
        assertEquals(SECRET, save.login!!.password)
        confirmDiscard()
        gone(save)
        last.verify()
        assertNull(app.getSystemService(ClipboardManager::class.java).primaryClip)
    }

    @Test
    fun noAnswerIsAFailureAndTryingAgainLooksFirst() {
        openVault()
        val save = request()
        isNew()
        val window = open(save)
        dart.answer("loginSave", null)
        assertTrue(shows(window, R.string.save_error))
        click(window, R.string.save_retry)
        dart.answer("loginCheck", "same", "message" to "already there")
        assertTrue(shows(window, "already there"))
        assertNull(save.login)
        // Nothing to hurry for.
        idle(60)
        assertFalse(window.get().isFinishing)
        click(window, R.string.save_close)
        assertTrue(window.get().isFinishing)
        assertEquals(emptyList<Boolean>(), reports())
    }

    @Test
    fun theAppClosesWhileItSaves() {
        openVault()
        val save = request()
        isNew()
        val window = open(save)
        app.detach(engine)
        assertFalse(app.vaultSaving)
        assertTrue(shows(window, R.string.save_error))
        assertEquals(SECRET, save.login!!.password)
    }

    @Test
    fun aRefusedLoginHasNoRetry() {
        openVault()
        val window = open(request())
        dart.answer("loginCheck", "refused", "message" to "reason")
        assertTrue(shows(window, "reason"))
        assertFalse(shows(window, R.string.save_retry))
        assertTrue(shows(window, R.string.save_copy))
    }

    // An account with another password

    private fun account(handle: String, title: String = "Shop", vault: Map<String, String> = personal) =
        mapOf("handle" to handle, "title" to title, "username" to NAME, "vault" to vault)

    private fun isKnown(vararg accounts: Map<String, Any>, method: String = "loginCheck") =
        dart.answer(method, "known", "accounts" to accounts.toList())

    @Test
    fun updatesAPasswordOnlyAfterAQuestion() {
        openVault()
        val save = request()
        isKnown(account("a"))
        val window = open(save)
        for (text in listOf("Shop", NAME, "Personal")) assertTrue(shows(window, text))
        assertTrue(shows(window, R.string.save_known))
        idle(60)
        assertEquals(0, dart.calls.size)
        assertFalse(app.vaultSaving)
        click(window, R.string.save_update)
        assertTrue(app.vaultSaving)
        val update = dart.answer("loginUpdate", "saved")!!
        assertEquals("a", update["handle"])
        assertEquals(save.token, update["save"])
        assertEquals(SECRET, update["password"])
        assertTrue(shows(window, "Saved to Personal"))
        assertFalse(app.vaultSaving)
        assertEquals(emptyList<Boolean>(), reports())
    }

    @Test
    fun theUserChoosesBetweenSeveralEntries() {
        openVault()
        val window = open(request())
        isKnown(account("a"), account("b", title = "", vault = work))
        assertTrue(shows(window, R.string.save_several))
        val buttons = views(window).filter { it.text.toString() == app.getString(R.string.save_update) }
        assertEquals(listOf("Update password, Shop, $NAME, Personal", "Update password, $NAME, Work"),
            buttons.map { it.contentDescription })
        // One of the titles is protected.
        assertEquals(1, views(window).count { it.text.toString() == app.getString(R.string.save_entry) })
        buttons[1].performClick()
        assertEquals("b", dart.answer("loginUpdate", "saved")!!["handle"])
        assertTrue(shows(window, "Saved to Work"))
    }

    @Test
    fun cancellingAnUpdateChangesNothing() {
        openVault()
        val save = request()
        val window = open(save)
        isKnown(account("a"))
        click(window, R.string.save_cancel)
        assertTrue(window.get().isFinishing)
        assertEquals(0, dart.calls.size)
        assertEquals(emptyList<Boolean>(), reports())
        gone(save)
    }

    /** In another vault there would be two logins for the same account. */
    @Test
    fun aFailedUpdateOffersNoOtherVault() {
        openVault()
        val window = open(request())
        isNew(personal, work)
        click(window, "Personal")
        isKnown(account("a", vault = work), method = "loginSave")
        assertTrue(shows(window, R.string.save_known))
        click(window, R.string.save_update)
        dart.answer("loginUpdate", "failed", "message" to "reason")
        assertTrue(shows(window, "reason"))
        assertTrue(shows(window, R.string.save_copy))
        assertFalse(shows(window, R.string.save_other_vault))
        assertFalse(app.vaultSaving)
        // The entry can be another one by now.
        click(window, R.string.save_retry)
        assertEquals("2", isKnown(account("b", vault = work))!!["vault"])
        // The failure had its own reason.
        assertFalse(shows(window, R.string.save_changed))
        click(window, R.string.save_update)
        assertEquals("b", dart.answer("loginUpdate", null)!!["handle"])
        assertTrue(shows(window, R.string.save_error))
        assertFalse(shows(window, R.string.save_other_vault))
    }

    @Test
    fun saysWhyAnAccountCannotBeUpdated() {
        openVault()
        val window = open(request())
        dart.answer("loginCheck", "known", "message" to "reason")
        assertTrue(shows(window, "reason"))
        assertFalse(shows(window, R.string.save_update))
        assertTrue(shows(window, R.string.save_retry))
        click(window, R.string.save_retry)
        dart.answer("loginCheck", "known", "accounts" to listOf(mapOf("handle" to "a")))
        assertTrue(shows(window, R.string.save_error))
    }

    @Test
    fun anEntryThatChangedAsksAgain() {
        openVault()
        val window = open(request())
        isKnown(account("a"))
        assertFalse(shows(window, R.string.save_changed))
        click(window, R.string.save_update)
        isKnown(account("b", title = "Renamed"), method = "loginUpdate")
        assertTrue(shows(window, R.string.save_changed))
        assertTrue(shows(window, "Renamed"))
        assertEquals(0, dart.calls.size)
        assertFalse(app.vaultSaving)
        click(window, R.string.save_update)
        assertEquals("b", dart.answer("loginUpdate", "saved")!!["handle"])
    }

    @Test
    fun afterALockItAsksLikeTheFirstTime() {
        openVault()
        val window = open(request())
        isKnown(account("a"))
        click(window, R.string.save_update)
        isKnown(account("b"), method = "loginUpdate")
        assertTrue(shows(window, R.string.save_changed))
        dart.tell("open", false)
        assertFalse(shows(window, R.string.save_changed))
        val back = leave(window)
        dart.tell("open", true)
        assertTrue(back())
        window.start().resume()
        isKnown(account("c"))
        assertTrue(shows(window, "Shop"))
        assertFalse(shows(window, R.string.save_changed))
        // The same if the window itself can unlock the vault.
        click(window, R.string.save_update)
        isKnown(account("d"), method = "loginUpdate")
        assertTrue(shows(window, R.string.save_changed))
        app.foreground(engine, false)
        dart.tell("open", false)
        assertTrue(shows(window, R.string.save_locked))
        val backAgain = leave(window)
        app.foreground(engine, true)
        dart.tell("open", true)
        assertTrue(backAgain())
        window.start().resume()
        isKnown(account("e"))
        assertTrue(shows(window, "Shop"))
        assertFalse(shows(window, R.string.save_changed))
    }

    @Test
    fun anEntryThatWasDeletedIsSavedAgain() {
        openVault()
        val window = open(request())
        isKnown(account("a", vault = work))
        click(window, R.string.save_update)
        dart.answer("loginUpdate", "new")
        assertFalse(app.vaultSaving)
        isNew(personal, work)
        assertTrue(app.vaultSaving)
        assertEquals("2", dart.answer("loginSave", "saved")!!["vault"])
        assertTrue(shows(window, "Saved to Work"))
        assertFalse(app.vaultSaving)
    }

    // Undo and Edit

    /** Up to the message that it is saved. */
    private fun saved(): Pair<PendingSave, ActivityController<SaveActivity>> {
        openVault()
        val save = request()
        val window = open(save)
        isNew()
        dart.answer("loginSave", "saved", "account" to account("a"))
        assertTrue(shows(window, "Saved to Personal"))
        assertFalse(shows(window, "Shop"))
        return save to window
    }

    private fun offers(window: ActivityController<SaveActivity>) =
        listOf(R.string.save_undo, R.string.save_edit, R.string.save_retry).filter { shows(window, it) }

    @Test
    fun aSavedLoginCanBeUndone() {
        val (save, window) = saved()
        assertEquals(listOf(R.string.save_undo, R.string.save_edit), offers(window))
        click(window, R.string.save_undo)
        assertTrue(app.vaultSaving)
        assertTrue(shows(window, R.string.save_saving))
        // Nobody can take that back.
        assertFalse(save.close())
        assertEquals(mapOf("save" to save.token), dart.answer("loginUndo", "undone"))
        assertFalse(app.vaultSaving)
        assertTrue(shows(window, R.string.save_undone))
        assertEquals(emptyList<Int>(), offers(window))
        assertEquals(emptyList<Pair<String, Any?>>(), dart.told)
        idle(6)
        assertTrue(window.get().isFinishing)
        assertEquals(listOf("forgetLogin" to save.token), dart.told)
        assertEquals(emptyList<Boolean>(), reports())
        gone(save)
    }

    @Test
    fun anUpdatedPasswordCanBeUndone() {
        openVault()
        val window = open(request())
        isKnown(account("a"))
        click(window, R.string.save_update)
        dart.answer("loginUpdate", "saved", "account" to account("b"))
        assertEquals(listOf(R.string.save_undo, R.string.save_edit), offers(window))
        click(window, R.string.save_undo)
        dart.answer("loginUndo", "undone")
        assertTrue(shows(window, R.string.save_undone))
    }

    @Test
    fun aFailedUndoShowsTheEntry() {
        val (_, window) = saved()
        // Without an answer the storage may have done it.
        for (outcome in listOf("failed", null)) {
            click(window, if (outcome == null) R.string.save_retry else R.string.save_undo)
            dart.answer("loginUndo", outcome)
            assertTrue(shows(window, R.string.save_undo_failed))
            for (text in listOf("Shop", NAME, "Personal")) assertTrue(shows(window, text))
            assertEquals(listOf(R.string.save_retry), offers(window))
            assertFalse(app.vaultSaving)
        }
        // Somebody has to look at the entry.
        idle(60)
        assertFalse(window.get().isFinishing)
        click(window, R.string.save_retry)
        dart.answer("loginUndo", "undone")
        assertTrue(shows(window, R.string.save_undone))
        assertFalse(shows(window, "Shop"))
        assertEquals(emptyList<Boolean>(), reports())
    }

    @Test
    fun aLoginThatChangedIsNotUndone() {
        val (_, window) = saved()
        click(window, R.string.save_undo)
        dart.answer("loginUndo", "changed", "message" to "reason")
        assertTrue(shows(window, "reason"))
        assertTrue(shows(window, "Shop"))
        assertEquals(emptyList<Int>(), offers(window))
        click(window, R.string.save_close)
        assertTrue(window.get().isFinishing)
        assertEquals(emptyList<Boolean>(), reports())
    }

    @Test
    fun undoWaitsForNobody() {
        val (_, window) = saved()
        val other = request(typed(username = "other"))
        isNew()
        assertTrue(other.writing)
        click(window, R.string.save_undo)
        assertTrue(shows(window, R.string.save_undo_failed))
        dart.answer("loginSave", "saved")
        click(window, R.string.save_retry)
        dart.answer("loginUndo", "undone")
        assertTrue(shows(window, R.string.save_undone))
    }

    @Test
    fun undoStaysWhileSomebodyTouchesTheWindow() {
        val (_, window) = saved()
        idle(7)
        window.get().onUserInteraction()
        idle(7)
        assertFalse(window.get().isFinishing)
        idle(2)
        assertTrue(window.get().isFinishing)
    }

    @Test
    fun nothingCanBeUndoneInAClosedVault() {
        val (_, window) = saved()
        dart.tell("open", false)
        assertTrue(shows(window, "Saved to Personal"))
        assertEquals(emptyList<Int>(), offers(window))
        assertTrue(shows(window, R.string.save_close))
    }

    @Test
    fun theLockHidesTheEntryOfAFailedUndo() {
        val (_, window) = saved()
        click(window, R.string.save_undo)
        dart.answer("loginUndo", "failed")
        dart.tell("open", false)
        assertTrue(shows(window, R.string.save_undo_failed))
        assertFalse(shows(window, "Shop"))
        assertEquals(emptyList<Int>(), offers(window))
    }

    @Test
    fun aVaultThatClosedAloneHidesItsEntry() {
        val (_, window) = saved()
        click(window, R.string.save_undo)
        dart.answer("loginUndo", "closed")
        assertTrue(shows(window, R.string.save_undo_failed))
        for (text in listOf("Shop", NAME)) assertFalse(shows(window, text))
        assertEquals(emptyList<Int>(), offers(window))
    }

    @Test
    fun undoGoesOnWithoutItsWindow() {
        for ((outcome, reported) in listOf("undone" to emptyList(), "failed" to listOf(true))) {
            val (save, window) = saved()
            click(window, R.string.save_undo)
            window.get().finish()
            window.pause().stop().destroy()
            dart.answer("loginUndo", outcome)
            // Without a window the login may still be there.
            assertEquals(reported, reports())
            gone(save)
        }
    }

    @Test
    fun editOpensAuthPass() {
        val (save, window) = saved()
        click(window, R.string.save_edit)
        assertEquals(listOf("editLogin" to save.token, "forgetLogin" to save.token), dart.told)
        assertEquals(MainActivity::class.java.name, shadowOf(window.get()).nextStartedActivity.component!!.className)
        assertTrue(window.get().isFinishing)
        gone(save)
    }

    /** It shows what is in the vault. */
    @Test
    fun theLockHidesTheEntryAndAsksAgain() {
        openVault()
        val window = open(request())
        isKnown(account("a"))
        dart.tell("open", false)
        assertFalse(shows(window, "Shop"))
        assertTrue(shows(window, R.string.save_closed))
        val back = leave(window)
        dart.tell("open", true)
        assertTrue(back())
        window.start().resume()
        isKnown(account("b"))
        assertTrue(shows(window, "Shop"))
        app.foreground(engine, false)
        dart.tell("open", false)
        assertFalse(shows(window, "Shop"))
        assertTrue(shows(window, R.string.save_locked))
        // Nobody asked for a window to unlock it.
        assertNull(shadowOf(window.get()).nextStartedActivity)
    }

    /** AuthPass keeps a vault with unsaved edits open behind its lock. */
    @Test
    fun theLockHidesTheEntryOfAVaultThatStaysOpen() {
        openVault()
        val window = open(request())
        isKnown(account("a"))
        app.sendBroadcast(Intent(Intent.ACTION_SCREEN_OFF))
        idle(1)
        assertFalse(shows(window, "Shop"))
        assertTrue(shows(window, R.string.save_closed))
        val back = leave(window)
        dart.tell("resumeDrafts", dart.lock)
        assertTrue(back())
        window.start().resume()
        isKnown(account("b"))
        assertTrue(shows(window, "Shop"))
    }

    @Test
    fun aChangeOfVaultsRevokesAPendingPasskeyChoice() {
        openVault()
        val session = app.passkeySession
        val grant = session.grant(APP, "example.com", emptyList())
        session.expect(grant)
        assertTrue(session.expects(grant.token, APP, "example.com"))
        dart.tell("invalidate", null)
        assertFalse(session.expects(grant.token, APP, "example.com"))
    }

    @Test
    fun theLockHidesTheChoiceOfVaults() {
        openVault()
        val window = open(request())
        isNew(personal, work)
        assertTrue(shows(window, "Work"))
        app.sendBroadcast(Intent(Intent.ACTION_SCREEN_OFF))
        idle(1)
        assertFalse(shows(window, "Work"))
        assertFalse(shows(window, "Personal"))
    }

    @Test
    fun aLateAnswerCannotShowVaultsAfterLocking() {
        openVault()
        val window = open(request())
        app.sendBroadcast(Intent(Intent.ACTION_SCREEN_OFF))
        idle(1)
        isNew(personal, work)
        assertFalse(shows(window, "Work"))
        assertFalse(shows(window, "Personal"))
    }

    @Test
    fun neverShowsTheEntryIfTheLockCameFirst() {
        openVault()
        val window = open(request())
        app.sendBroadcast(Intent(Intent.ACTION_SCREEN_OFF))
        idle(1)
        isKnown(account("a"))
        assertFalse(shows(window, "Shop"))
        assertTrue(shows(window, R.string.save_closed))
    }

    /** The other one can change the entry. */
    @Test
    fun anUpdateWaitsForAnotherSaveAndAsksAgain() {
        openVault()
        val save = request()
        val window = open(save)
        isKnown(account("a"))
        val other = request(typed(username = "other"))
        isNew()
        assertTrue(other.writing)
        click(window, R.string.save_update)
        assertTrue(save.waiting)
        assertTrue(shows(window, R.string.save_saving))
        dart.answer("loginSave", "saved")
        isKnown(account("b"))
        assertTrue(shows(window, "Shop"))
        assertTrue(shows(window, R.string.save_changed))
        click(window, R.string.save_update)
        assertEquals("b", dart.answer("loginUpdate", "saved")!!["handle"])
    }

    @Test
    fun aClosedVaultCanBeOpenedMeanwhile() {
        val save = request()
        val window = open(save)
        assertTrue(shows(window, R.string.save_locked))
        openVault()
        click(window, R.string.save_unlock)
        isNew()
        dart.answer("loginSave", "saved")
        assertTrue(shows(window, "Saved to Personal"))
    }

    @Test
    fun theVaultIsClosedBeforeItIsWritten() {
        openVault()
        val save = request(typed(username = null))
        isNew()
        val window = open(save)
        dart.tell("open", false)
        click(window, R.string.save_without)
        assertTrue(shows(window, R.string.save_closed))
        assertEquals(0, dart.calls.size)
    }

    @Test
    fun aFormWithoutAPasswordIsExplained() {
        for ((problem, text) in listOf(
            SaveProblem.DIFFERENT to R.string.save_different, SaveProblem.HIDDEN to R.string.save_unreadable,
            SaveProblem.EMPTY to R.string.save_unreadable, SaveProblem.UNCLEAR to R.string.save_unreadable,
        )) {
            val window = open(request(problem))
            assertTrue(shows(window, text))
            assertFalse(shows(window, R.string.save_retry))
            assertFalse(shows(window, R.string.save_copy))
            click(window, R.string.save_close)
            assertTrue(window.get().isFinishing)
        }
        assertEquals(emptyList<Boolean>(), reports())
        openVault()
        val window = open(request(SaveProblem.DIFFERENT))
        dart.answer("loginTexts", "", "texts" to mapOf("different" to "verschieden"))
        assertTrue(shows(window, "verschieden"))
    }

    @Test
    fun anExceptionWhileReadingIsNoCrashAndNotLost() {
        val save = app.saves.add { throw IllegalStateException(SECRET) }
        save.start()
        assertTrue(shows(open(save), R.string.save_unreadable))
        assertTrue(ShadowLog.getLogs().none { SECRET in it.msg || it.throwable?.message == SECRET })
    }

    @Test
    fun aCheckThatTakesTooLongCountsAsFailed() {
        openVault()
        val window = open(request())
        val late = dart.calls.single()
        idle(11)
        assertTrue(shows(window, R.string.save_saving))
        idle(50)
        assertTrue(shows(window, R.string.save_error))
        dart.calls.clear()
        dart.calls += late
        isNew()
        assertEquals(0, dart.calls.size)
        assertTrue(shows(window, R.string.save_error))
    }

    // The window

    /** Otherwise a tap on the icon of a browser closes it. */
    @Test
    fun alwaysGetsATaskOfItsOwn() {
        app.startIntentSender(app.saveWindow("token"), null, 0, 0, 0)
        val intent = shadowOf(app).nextStartedActivity
        assertEquals(SaveActivity::class.java.name, intent.component!!.className)
        assertEquals("token", intent.data!!.schemeSpecificPart)
        val own = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_MULTIPLE_TASK
        assertEquals(own, intent.flags and own)
        assertNull(intent.extras)
    }

    /** Somebody leaves the window for another app. The result says whether it came back. */
    private fun leave(window: ActivityController<SaveActivity>): () -> Boolean {
        window.pause().stop()
        return task(window.get().intent)
    }

    /** The recent apps have only the task of the window. */
    private fun task(intent: Intent): () -> Boolean {
        val task = ShadowAppTask.newInstance()
        val shadow = Shadow.extract<ShadowAppTask>(task)
        shadow.setTaskInfo(ActivityManager.RecentTaskInfo().apply { baseIntent = intent })
        shadowOf(app.getSystemService(ActivityManager::class.java)).setAppTasks(listOf(task))
        return { shadow.hasMovedToFront() }
    }

    @Test
    fun comesBackOnceTheVaultIsOpen() {
        val window = open(request())
        assertTrue(shows(window, R.string.save_locked))
        val back = leave(window)
        openVault(clear = false)
        assertEquals(true, back())
        window.start().resume()
        isNew()
        dart.answer("loginSave", "saved")
        assertTrue(shows(window, "Saved to Personal"))
    }

    /** AuthPass keeps unsaved edits behind its lock, so nothing is opened again. */
    @Test
    fun comesBackOnceTheLockIsGone() {
        openVault()
        app.sendBroadcast(Intent(Intent.ACTION_SCREEN_OFF))
        idle(1)
        val window = open(request())
        assertTrue(shows(window, R.string.save_closed))
        val back = leave(window)
        dart.tell("lostLogins", null)
        assertEquals(false, back())
        dart.tell("resumeDrafts", dart.lock)
        assertEquals(true, back())
        isNew()
    }

    @Test
    fun comesBackAgainIfTheVaultWasClosedAgain() {
        val window = open(request())
        repeat(2) {
            val back = leave(window)
            if (it == 0) openVault(clear = false) else dart.tell("open", true)
            assertEquals(true, back())
            window.start().resume()
            dart.tell("open", false)
            isNew()
            assertTrue(shows(window, R.string.save_closed))
        }
    }

    /** The user can be looking for the username in AuthPass. */
    @Test
    fun aQuestionComesBackOnlyOnce() {
        openVault()
        val window = open(request(typed(username = null)))
        isNew()
        assertTrue(shows(window, R.string.save_no_username))
        val back = leave(window)
        dart.tell("lostLogins", null)
        assertEquals(true, back())
        assertTrue(shows(window, R.string.save_no_username))
        window.start().resume()
        val again = leave(window)
        dart.tell("lostLogins", null)
        assertEquals(false, again())
    }

    @Test
    fun comesBackAfterAndroidRemovedTheWindow() {
        val save = request()
        val window = open(save)
        val back = leave(window)
        window.destroy()
        openVault(clear = false)
        assertEquals(true, back())
        val again = open(save)
        isNew()
        dart.answer("loginSave", "saved")
        assertTrue(shows(again, "Saved to Personal"))
    }

    @Test
    fun aWindowThatNeverAppearedOpensWithAuthPass() {
        val save = request()
        openVault(clear = false)
        val intent = shadowOf(app).nextStartedActivity
        assertEquals(SaveActivity::class.java.name, intent.component!!.className)
        assertEquals(save.token, intent.data!!.schemeSpecificPart)
        val window = open(save)
        // Only the newest one stays, if Android opens its own after all.
        val late = open(save)
        assertTrue(window.get().isFinishing)
        window.pause().stop().destroy()
        isNew()
        dart.answer("loginSave", "saved")
        assertTrue(shows(late, "Saved to Personal"))
        assertEquals(emptyList<Boolean>(), reports())
    }

    /** Such as edits that somebody has to save in AuthPass first. */
    @Test
    fun aReasonThatWasReadDoesNotComeBack() {
        openVault()
        val window = open(request())
        dart.answer("loginCheck", "failed", "message" to "reason")
        assertTrue(shows(window, "reason"))
        val back = leave(window)
        dart.tell("lostLogins", null)
        assertEquals(false, back())
        assertEquals(0, dart.calls.size)
    }

    @Test
    fun aReasonThatNobodyReadComesBack() {
        openVault()
        val window = open(request())
        val back = leave(window)
        dart.answer("loginCheck", "failed", "message" to "reason")
        dart.tell("lostLogins", null)
        assertEquals(true, back())
        isNew()
    }

    @Test
    fun whatWasSavedInTheBackgroundComesBack() {
        openVault()
        val window = open(request())
        val back = leave(window)
        isNew()
        dart.answer("loginSave", "saved")
        dart.tell("lostLogins", null)
        assertEquals(true, back())
        assertTrue(shows(window, "Saved to Personal"))
    }

    @Test
    fun severalComeBackOneAfterTheOther() {
        listOf(open(request()), open(request(typed(username = "ben")))).forEach { leave(it) }
        openVault(clear = false)
        assertEquals(1, dart.calls.count { it.method == "loginCheck" })
        dart.tell("lostLogins", null)
        assertEquals(2, dart.calls.count { it.method == "loginCheck" })
    }

    @Test
    fun staysAwayWhileAuthPassIsInTheBackgroundOrTheVaultIsClosed() {
        val window = open(request())
        val back = leave(window)
        openVault(visible = false)
        dart.tell("lostLogins", null)
        assertEquals(false, back())
        dart.tell("open", false)
        app.foreground(engine, true)
        dart.tell("lostLogins", null)
        assertEquals(false, back())
        assertEquals(0, dart.calls.size)
    }

    @Test
    fun doesNotComeBackWhileSomebodyLooksAtIt() {
        openVault()
        val window = open(request(typed(username = null)))
        isNew()
        dart.tell("lostLogins", null)
        leave(window).let { back ->
            dart.tell("lostLogins", null)
            // It wasn't used up before.
            assertEquals(true, back())
        }
    }

    @Test
    fun turningThePhoneKeepsTheQuestion() {
        openVault()
        val save = request(typed(username = null))
        isNew()
        val window = open(save)
        views(window).filterIsInstance<EditText>().single().setText("some")
        window.recreate()
        assertEquals("some", views(window).filterIsInstance<EditText>().single().text.toString())
        idle(300)
        assertEquals(SECRET, save.login!!.password)
    }

    @Test
    fun theQuestionWaitsInTheBackground() {
        openVault()
        val save = request(typed(username = null))
        isNew()
        val window = open(save)
        window.pause().stop()
        idle(3600)
        window.start().resume()
        assertTrue(shows(window, R.string.save_no_username))
        assertNotNull(save.login)
    }

    @Test
    fun backGivesUpWithoutAMessage() {
        openVault()
        val save = request(typed(username = null))
        isNew()
        val window = open(save)
        back(window)
        assertTrue(window.get().isFinishing)
        window.pause().stop().destroy()
        gone(save)
        assertEquals(emptyList<Boolean>(), reports())
    }

    /** As Android does it, because the app uses the new way from Android 13. */
    @Suppress("DEPRECATION")
    private fun back(window: ActivityController<SaveActivity>) {
        if (Build.VERSION.SDK_INT < 33) return window.get().onBackPressed()
        // The one of the window only passes callbacks on to the one of its view.
        val dispatcher: Any = ReflectionHelpers.getField(window.get().onBackInvokedDispatcher, "mActualDispatcher")
        ReflectionHelpers.callInstanceMethod<OnBackInvokedCallback>(dispatcher, "getTopCallback").onBackInvoked()
    }

    @Test
    fun nobodyCanTakeBackAWrite() {
        openVault()
        val save = request()
        isNew()
        val window = open(save)
        assertNull(cancel(window))
        back(window)
        assertFalse(window.get().isFinishing)
        dart.answer("loginSave", "saved")
        assertTrue(shows(window, "Saved to Personal"))
    }

    private fun cancel(window: ActivityController<SaveActivity>): View? {
        val found = arrayListOf<View>()
        window.get().findViewById<View>(android.R.id.content).findViewsWithText(
            found, app.getString(R.string.save_cancel), View.FIND_VIEWS_WITH_CONTENT_DESCRIPTION)
        return found.singleOrNull()
    }

    @Test
    fun theOtherAppClosesTheWindow() {
        openVault()
        val save = request(typed(username = null))
        isNew()
        val window = open(save)
        assertNotNull(cancel(window))
        window.get().finish()
        window.pause().stop().destroy()
        gone(save)
        assertEquals(listOf(false), reports())
    }

    @Test
    fun theSaveGoesOnWithoutItsWindow() {
        openVault()
        val saved = request()
        isNew()
        close(open(saved))
        assertEquals(emptyList<Boolean>(), reports())
        dart.answer("loginSave", "saved")
        gone(saved)
        assertEquals(listOf(true), reports())
        val failed = request()
        isNew()
        close(open(failed))
        dart.answer("loginSave", "failed")
        gone(failed)
        assertEquals(listOf(true, false), reports())
    }

    @Test
    fun aCheckGoesOnWithoutItsWindowUnlessItHasToAsk() {
        openVault()
        val save = request()
        close(open(save))
        isNew()
        dart.answer("loginSave", "saved")
        gone(save)
        assertEquals(listOf(true), reports())
        val question = request(typed(username = null))
        close(open(question))
        isNew()
        assertEquals(0, dart.calls.size)
        gone(question)
        assertEquals(listOf(true, false), reports())
    }

    private fun close(window: ActivityController<SaveActivity>) {
        window.get().finish()
        window.pause().stop().destroy()
    }

    @Test
    fun savedInTheBackgroundIsShownLater() {
        openVault()
        val save = request()
        isNew()
        val window = open(save)
        window.pause().stop()
        dart.answer("loginSave", "saved")
        idle(60)
        assertFalse(window.get().isFinishing)
        assertEquals(1, markers().size)
        window.start().resume()
        assertEquals(0, markers().size)
        idle(6)
        assertTrue(window.get().isFinishing)
    }

    /** Android can remove a window in the background and bring it back later. */
    @Test
    fun aRemovedWindowCanComeBackForAWhile() {
        openVault()
        val save = request(typed(username = null))
        isNew()
        open(save).pause().stop().destroy()
        idle(100)
        val again = open(save)
        assertTrue(shows(again, R.string.save_no_username))
        idle(600)
        assertNotNull(save.login)
        again.pause().stop().destroy()
        idle(121)
        gone(save)
        assertEquals(listOf(false), reports())
    }

    @Test
    fun aWindowThatNeverAppears() {
        val lost = request()
        idle(119)
        assertNotNull(lost.login)
        idle(2)
        gone(lost)
        assertEquals(listOf(false), reports())
    }

    @Test
    fun aSaveThatTakesLongerThanTheWaitForAWindow() {
        openVault()
        val save = request()
        isNew()
        idle(121)
        assertNotNull(save.login)
        dart.answer("loginSave", "saved")
        idle(121)
        gone(save)
        assertEquals(listOf(true), reports())
    }

    // After the process ended

    @Test
    fun aRestoredWindowSaysThatTheLoginIsLost() {
        request()
        val marker = markers().keys.single()
        // Only the marker is left in a new process.
        val next = PendingSaves(app, app.getSharedPreferences("pending_saves", 0))
        assertEquals(listOf(marker), next.lost().map { it.id })
        app.getSharedPreferences("pending_saves", 0).edit()
            .putString("old", "1700000000000").putString("late", "1700000000001 saved").commit()
        val window = window("old").setup()
        assertTrue(shows(window, R.string.save_failed))
        val shown = views(window).map { it.text.toString() }
        assertEquals(1, shown.count { it.startsWith("An earlier login from ") && it.endsWith(" wasn’t saved.") })
        assertEquals(1, shown.count { it.startsWith("An earlier login from ") && it.endsWith(" was saved.") })
        // Not before somebody has read it.
        assertEquals(3, markers().size)
        click(window, R.string.save_close)
        assertEquals(setOf(marker), markers().keys)
    }

    @Test
    fun aRestoredWindowDoesNotCallASavedLoginLost() {
        app.getSharedPreferences("pending_saves", 0).edit().putString("late", "1700000000001 saved").commit()
        val window = window("late").setup()
        assertTrue(shows(window, R.string.save_title))
        assertFalse(shows(window, R.string.save_failed))
    }

    @Test
    fun aWindowWithNothingToSayClosesAtOnce() {
        assertTrue(window("unknown").create().get().isFinishing)
    }

    @Test
    fun theNextSaveReportsTheLostOne() {
        app.getSharedPreferences("pending_saves", 0).edit().putString("old", "1700000000000").commit()
        openVault()
        val save = request()
        isNew()
        val window = open(save)
        dart.answer("loginSave", "saved")
        assertTrue(views(window).any { it.text.endsWith(" wasn’t saved.") })
        idle(60)
        assertFalse(window.get().isFinishing)
        click(window, R.string.save_close)
        assertEquals(0, markers().size)
    }

    @Test
    fun theAppReportsLostLogins() {
        openVault()
        app.getSharedPreferences("pending_saves", 0).edit()
            .putString("old", "1700000000000").putString("broken", "x").commit()
        request()
        assertEquals(listOf(mapOf("id" to "old", "time" to 1700000000000, "saved" to false)), dart.tell("lostLogins", null))
        dart.tell("forgetLostLogins", listOf("old"))
        assertEquals(emptyList<Any>(), dart.tell("lostLogins", null))
        assertTrue("old" !in markers())
    }

    @Test
    fun nothingAboutTheLoginIsStoredOrLogged() {
        openVault()
        val save = request(typed(site = WebDomain("https", "shop.example.net")))
        val stored = markers().toString()
        isNew()
        val window = open(save)
        dart.answer("loginSave", "failed")
        val logs = ShadowLog.getLogs().joinToString("\n") { "${it.msg} ${it.throwable}" }
        for (private in listOf(NAME, SECRET, "shop.example", "Personal")) {
            assertFalse(private, private in stored)
            assertFalse(private, private in logs)
        }
        val question = open(request(typed(username = null)))
        isNew()
        views(question).filterIsInstance<EditText>().single().setText("a draft")
        for (shown in listOf(window, question)) {
            val state = Bundle()
            shown.saveInstanceState(state)
            assertFalse(SECRET in state.toString())
            assertFalse("a draft" in state.toString())
        }
    }

    // Several at once

    @Test
    fun onlyWritingWaitsForItsTurn() {
        openVault()
        val first = request(typed(username = null))
        isNew()
        val firstWindow = open(first)
        val second = request()
        isNew()
        val secondWindow = open(second)
        val writing = dart.calls.single()
        dart.calls.clear()
        // The first one only waited for an answer, and now waits for the second.
        click(firstWindow, R.string.save_without)
        assertEquals(0, dart.calls.size)
        assertTrue(shows(firstWindow, R.string.save_saving))
        dart.calls += writing
        dart.answer("loginSave", "saved")
        assertTrue(shows(secondWindow, "Saved to Personal"))
        isNew()
        dart.answer("loginSave", "saved")
        assertTrue(shows(firstWindow, "Saved to Personal"))
    }

    @Test
    fun waitsForAPasskey() {
        openVault()
        val passkey = Any()
        app.beginVaultSave(passkey, MethodChannel(dart, "unused")) {}
        val save = request()
        val window = open(save)
        // It would only hear that the vault is busy.
        assertEquals(0, dart.calls.size)
        assertTrue(shows(window, R.string.save_saving))
        app.endVaultSave(passkey)
        isNew()
        dart.answer("loginSave", "saved")
        assertTrue(shows(window, "Saved to Personal"))
    }

    @Test
    fun waitsForAPasskeyThatStartsDuringTheCheck() {
        openVault()
        val window = open(request())
        val passkey = Any()
        app.beginVaultSave(passkey, MethodChannel(dart, "unused")) {}
        isNew()
        assertEquals(0, dart.calls.size)
        app.endVaultSave(passkey)
        // The passkey can have changed what is in the vault.
        isNew()
        dart.answer("loginSave", "saved")
        assertTrue(shows(window, "Saved to Personal"))
    }

    @Test
    fun aVaultThatIsBusyDuringTheCheckIsNoFailure() {
        openVault()
        val window = open(request())
        val passkey = Any()
        app.beginVaultSave(passkey, MethodChannel(dart, "unused")) {}
        dart.answer("loginCheck", "failed", "message" to "busy")
        assertTrue(shows(window, R.string.save_saving))
        app.endVaultSave(passkey)
        isNew()
        dart.answer("loginSave", "saved")
        assertTrue(shows(window, "Saved to Personal"))
    }

    @Test
    fun nobodyInLineIsForgottenIfTheAppCloses() {
        openVault()
        val first = open(request())
        isNew()
        val others = listOf(request(), request())
        val windows = others.map(::open)
        app.detach(engine)
        assertTrue(shows(first, R.string.save_error))
        for (window in windows) {
            assertTrue(shows(window, R.string.save_locked))
        }
        assertFalse(others.any { it.waiting })
    }

    @Test
    fun staysInLineWithoutItsWindow() {
        openVault()
        val passkey = Any()
        app.beginVaultSave(passkey, MethodChannel(dart, "unused")) {}
        val save = request()
        close(open(save))
        app.endVaultSave(passkey)
        isNew()
        dart.answer("loginSave", "saved")
        gone(save)
        assertEquals(listOf(true), reports())
    }

    @Test
    fun whoeverGivesUpLeavesTheLine() {
        openVault()
        val passkey = Any()
        app.beginVaultSave(passkey, MethodChannel(dart, "unused")) {}
        val window = open(request())
        back(window)
        assertTrue(window.get().isFinishing)
        app.endVaultSave(passkey)
        assertEquals(0, dart.calls.size)
    }

    // Who may open it

    @Test
    fun onlyAuthPassCanOpenTheWindow() {
        val info = app.packageManager.getActivityInfo(
            android.content.ComponentName(app, SaveActivity::class.java), 0)
        assertFalse(info.exported)
        assertNull(info.taskAffinity)
        // Android removes such a task once somebody opens another app.
        assertEquals(0, info.flags and ActivityInfo.FLAG_EXCLUDE_FROM_RECENTS)
    }
}
