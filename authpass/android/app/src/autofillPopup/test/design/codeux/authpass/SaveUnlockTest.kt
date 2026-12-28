package design.codeux.authpass

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Looper
import android.view.View
import android.view.ViewGroup
import android.widget.EditText
import android.widget.TextView
import design.codeux.autofill_service.WebDomain
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.withoutFlutter
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.StandardMethodCodec
import java.nio.ByteBuffer
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Before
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
import org.robolectric.shadows.ShadowDialog
import org.robolectric.util.ReflectionHelpers

private const val SECRET = "synthetic"

/** Saving a login while no vault is open. Uses the real windows. Only Dart and what
 * Flutter draws are replaced. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [31, 34], application = PopupApplication::class)
class SaveUnlockTest {
    private val app get() = RuntimeEnvironment.getApplication() as PopupApplication

    /** One engine. AuthPass has one, and every window that unlocks a vault. */
    private class Dart : BinaryMessenger {
        class Call(val method: String, val arguments: Map<*, *>?, val reply: BinaryMessenger.BinaryReply)

        val calls = mutableListOf<Call>()

        /** What it is told without an answer, and for which save. */
        val told = mutableListOf<Pair<String, Any?>>()
        var lock: Any? = null
        private var handler: BinaryMessenger.BinaryMessageHandler? = null
        val engine: FlutterEngine = mock(FlutterEngine::class.java).also {
            val executor = mock(DartExecutor::class.java)
            `when`(executor.binaryMessenger).thenReturn(this)
            `when`(it.dartExecutor).thenReturn(executor)
        }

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

        fun tell(method: String, arguments: Any?) {
            val message = StandardMethodCodec.INSTANCE.encodeMethodCall(MethodCall(method, arguments))
            message.rewind()
            handler!!.onMessage(message) {}
        }

        /** Answers the only open question, which must be [method]. */
        fun answer(method: String, outcome: String?, vararg more: Pair<String, Any>): Map<*, *>? {
            val call = calls.single()
            assertEquals(method, call.method)
            calls.clear()
            reply(call, outcome, *more)
            return call.arguments
        }

        fun reply(call: Call, outcome: String?, vararg more: Pair<String, Any>) {
            val envelope = StandardMethodCodec.INSTANCE.encodeSuccessEnvelope(
                outcome?.let { mapOf("outcome" to it, *more) })
            envelope.rewind()
            call.reply.reply(envelope)
        }

        fun isNew(vararg vaults: Map<String, String>, open: Boolean = false) =
            answer("loginCheck", "new", "vaults" to vaults.toList(), "open" to open)
    }

    class TestedWindow : SaveUnlockActivity() {
        var missing = 0
        override fun createFlutterFragment(): FlutterFragment = super.createFlutterFragment().withoutFlutter(engine)
        fun unlock() = answer(engine) { missing++ }
        val back get() = !blocksBack()

        companion object {
            lateinit var engine: FlutterEngine
        }
    }

    private val authPass = Dart()
    private val dart = Dart()
    private val personal = mapOf("id" to "1", "name" to "Personal")
    private val work = mapOf("id" to "2", "name" to "Work")

    @Before
    fun engine() {
        TestedWindow.engine = dart.engine
    }

    private fun idle(seconds: Long) = shadowOf(Looper.getMainLooper()).idleFor(seconds, TimeUnit.SECONDS)

    private fun request(username: String? = "someone", site: WebDomain? = null) =
        app.saves.add { TypedLogin("app.fixture", site, username, SECRET) }.also { it.start() }

    private fun open(save: PendingSave) = Robolectric.buildActivity(SaveActivity::class.java,
        Intent().setData(Uri.fromParts("authpass-save", save.token, null))).setup()

    /** The window that [below] wants to open now. Null if it doesn't. */
    private fun started(below: Activity): Intent? = shadowOf(below).nextStartedActivity

    /** Opens it as Android does, without a vault yet. */
    private fun above(below: ActivityController<SaveActivity>): ActivityController<TestedWindow> {
        val intent = started(below.get())!!
        assertEquals(SaveUnlockActivity::class.java.name, intent.component!!.className)
        // It has to be on top of the window below.
        assertEquals(0, intent.flags and Intent.FLAG_ACTIVITY_NEW_TASK)
        assertNull(intent.extras)
        below.pause()
        // Robolectric doesn't read enableOnBackInvokedCallback from the manifest.
        if (Build.VERSION.SDK_INT >= 33) {
            ReflectionHelpers.callInstanceMethod<Unit>(app.applicationInfo, "setEnableOnBackInvokedCallback",
                ReflectionHelpers.ClassParameter.from(Boolean::class.javaPrimitiveType, true))
        }
        val window = Robolectric.buildActivity(TestedWindow::class.java, intent).setup()
        below.stop()
        return window
    }

    private fun texts(view: View): List<TextView> = when (view) {
        is TextView -> listOf(view)
        is ViewGroup -> (0 until view.childCount).flatMap { texts(view.getChildAt(it)) }
        else -> emptyList()
    }

    /** What is asked on top of the unlocked vault. */
    private val question get() = ShadowDialog.getLatestDialog()?.takeIf { it.isShowing }
    private fun views() = texts(question!!.window!!.decorView)
    private fun views(window: ActivityController<SaveActivity>) =
        texts(window.get().findViewById(android.R.id.content))

    private fun shows(text: String) = views().any { it.text.toString() == text }
    private fun shows(text: Int) = shows(app.getString(text))
    private fun shows(window: ActivityController<SaveActivity>, text: Int) =
        views(window).any { it.text.toString() == app.getString(text) }

    private fun click(text: String) = views().single { it.text.toString() == text }.performClick()
    private fun click(text: Int) = click(app.getString(text))

    /** Android shows the window below again, and then removes the one on top. */
    private fun leave(above: ActivityController<TestedWindow>, below: ActivityController<SaveActivity>) {
        assertTrue(above.get().isFinishing)
        above.pause()
        below.start().resume()
        above.stop().destroy()
    }

    private fun reports() = app.saves.lost().map { it.saved }

    private fun startAuthPass(visible: Boolean = false) {
        app.launcher(authPass.engine, Robolectric.buildActivity(MainActivity::class.java).get())
        app.foreground(authPass.engine, visible)
    }

    // Unlocking

    @Test
    fun opensTheVaultAndSavesThere() {
        val save = request()
        val below = open(save)
        val above = above(below)
        assertNull(question)
        assertTrue(above.get().window.decorView.filterTouchesWhenObscured)
        above.get().unlock()
        assertTrue(shows(R.string.save_saving))
        assertEquals(SECRET, dart.isNew(personal)!!["password"])
        assertFalse(above.get().back)
        assertEquals("1", dart.answer("loginSave", "saved")!!["vault"])
        assertTrue(shows("Saved to Personal"))
        assertTrue(above.get().back)
        assertFalse(app.vaultSaving)
        assertEquals(emptyList<Boolean>(), reports())
        idle(6)
        assertTrue(above.get().isFinishing)
        assertTrue(below.get().isFinishing)
        assertNull(question)
        assertNull(app.saves.find(save.token))
    }

    @Test
    fun opensOnlyOnceByItself() {
        val below = open(request())
        val above = above(below)
        above.get().finish()
        leave(above, below)
        assertNull(started(below.get()))
        assertTrue(shows(below, R.string.save_locked))
        assertTrue(shows(below, R.string.save_copy))
        texts(below.get().findViewById(android.R.id.content))
            .single { it.text == app.getString(R.string.save_unlock) }.performClick()
        above(below).get().unlock()
        dart.isNew(personal)
        dart.answer("loginSave", "saved")
        assertTrue(shows("Saved to Personal"))
    }

    /** Nobody may write what AuthPass has open but locked, with unsaved edits. */
    @Test
    fun neverOpensAVaultThatAuthPassHolds() {
        startAuthPass()
        authPass.tell("open", true)
        app.sendBroadcast(Intent(Intent.ACTION_SCREEN_OFF))
        idle(1)
        val below = open(request())
        assertTrue(shows(below, R.string.save_closed))
        assertNull(started(below.get()))
        // Without edits AuthPass closes the vault a moment later.
        authPass.tell("open", false)
        assertTrue(shows(below, R.string.save_locked))
        assertNotNull(started(below.get()))
    }

    @Test
    fun aWindowThatNobodyNeedsCloses() {
        val save = request()
        val below = open(save)
        val intent = started(below.get())!!
        startAuthPass(visible = true)
        authPass.tell("open", true)
        save.openVault()
        val window = Robolectric.buildActivity(TestedWindow::class.java, intent).create()
        assertTrue(window.get().isFinishing)
        assertEquals(1, authPass.calls.size)
        val unknown = Intent().setData(Uri.fromParts("authpass-save", "unknown", null))
        assertTrue(Robolectric.buildActivity(TestedWindow::class.java, unknown).create().get().isFinishing)
    }

    @Test
    fun theLoginStaysWhileSomebodyTypesAMasterPassword() {
        val save = request()
        val below = open(save)
        val above = above(below)
        // Android can remove the window below.
        below.destroy()
        idle(900)
        assertEquals(SECRET, save.login!!.password)
        above.get().unlock()
        dart.isNew(personal)
        dart.answer("loginSave", "saved")
        assertTrue(shows("Saved to Personal"))
    }

    // Questions

    @Test
    fun asksOnTopOfTheVault() {
        val above = above(open(request(username = null)))
        above.get().unlock()
        dart.isNew(personal, work)
        assertTrue(shows(R.string.save_no_username))
        views().filterIsInstance<EditText>().single().setText("anna")
        click(R.string.save_store)
        assertEquals("anna", dart.isNew(personal, work)!!["username"])
        assertTrue(shows(R.string.save_vault))
        click("Work")
        assertEquals("2", dart.answer("loginSave", "saved")!!["vault"])
        assertTrue(shows("Saved to Work"))
    }

    @Test
    fun anotherVaultCanBeUnlocked() {
        val above = above(open(request()))
        above.get().unlock()
        dart.answer("loginCheck", "failed", "message" to "excluded")
        assertTrue(shows("excluded"))
        click(R.string.save_other_vault)
        assertNull(question)
        assertEquals(1, above.get().missing)
        above.get().unlock()
        // Only the user decides, also if it is the only one that can take it.
        dart.isNew(work)
        assertTrue(shows(R.string.save_vault))
        click("Work")
        dart.answer("loginSave", "saved")
        assertTrue(shows("Saved to Work"))
    }

    @Test
    fun whoeverLeavesTheListOfVaultsGetsNoNewWindow() {
        val below = open(request())
        val above = above(below)
        above.get().unlock()
        dart.answer("loginCheck", "failed", "message" to "excluded")
        click(R.string.save_other_vault)
        above.get().finish()
        leave(above, below)
        assertNull(started(below.get()))
        assertTrue(shows(below, R.string.save_locked))
    }

    // An account with another password

    private fun isKnown(from: Dart = dart, handle: String = "a") = from.answer("loginCheck", "known", "accounts" to
        listOf(mapOf("handle" to handle, "title" to "Shop", "username" to "someone", "vault" to personal)))

    @Test
    fun updatesAPasswordInTheUnlockedVault() {
        val above = above(open(request()))
        above.get().unlock()
        isKnown()
        assertTrue(shows("Shop"))
        click(R.string.save_update)
        assertFalse(above.get().back)
        dart.answer("loginUpdate", "failed", "message" to "reason")
        assertTrue(shows("reason"))
        assertFalse(shows(R.string.save_other_vault))
        click(R.string.save_retry)
        isKnown(handle = "b")
        click(R.string.save_update)
        assertEquals("b", dart.answer("loginUpdate", "saved")!!["handle"])
        assertTrue(shows("Saved to Personal"))
    }

    private val account get() = mapOf("handle" to "a", "title" to "Shop", "username" to "someone", "vault" to personal)

    private fun saved(above: ActivityController<TestedWindow>) {
        above.get().unlock()
        dart.isNew(personal)
        dart.answer("loginSave", "saved", "account" to account)
        assertTrue(shows(R.string.save_undo))
        // The vault isn't open in AuthPass.
        assertFalse(shows(R.string.save_edit))
    }

    @Test
    fun undoesInTheUnlockedVault() {
        val save = request()
        val above = above(open(save))
        saved(above)
        click(R.string.save_undo)
        assertFalse(above.get().back)
        assertEquals(save.token, dart.answer("loginUndo", "failed")!!["save"])
        assertTrue(above.get().back)
        assertTrue(shows("Shop"))
        click(R.string.save_retry)
        dart.answer("loginUndo", "undone")
        assertTrue(shows(R.string.save_undone))
        idle(6)
        assertTrue(above.get().isFinishing)
        assertEquals(listOf("forgetLogin" to save.token), dart.told)
    }

    @Test
    fun undoStaysWhileSomebodyTouchesTheUnlockedVault() {
        val above = above(open(request()))
        saved(above)
        idle(7)
        above.get().onUserInteraction()
        idle(7)
        assertFalse(above.get().isFinishing)
        idle(2)
        assertTrue(above.get().isFinishing)
    }

    @Test
    fun undoGoesAwayWithTheUnlockedVault() {
        val below = open(request())
        val above = above(below)
        saved(above)
        app.saves.lock()
        leave(above, below)
        assertTrue(views(below).any { it.text.toString() == "Saved to Personal" })
        assertFalse(shows(below, R.string.save_undo))
        assertEquals(0, dart.calls.size)
    }

    /** AuthPass can have an old copy, which has the login. */
    @Test
    fun saysSoIfAuthPassOpenedDuringAnUndo() {
        val below = open(request())
        val above = above(below)
        saved(above)
        click(R.string.save_undo)
        startAuthPass(visible = true)
        authPass.tell("open", true)
        dart.answer("loginUndo", "undone")
        assertTrue(shows(R.string.save_undo_failed))
        assertFalse(shows(R.string.save_retry))
    }

    @Test
    fun neverUndoesWhatAuthPassHasOpenNow() {
        val above = above(open(request()))
        saved(above)
        startAuthPass(visible = true)
        authPass.tell("open", true)
        authPass.calls.clear()
        click(R.string.save_undo)
        assertEquals(0, dart.calls.size + authPass.calls.size)
        assertTrue(above.get().isFinishing)
        assertEquals(emptyList<Boolean>(), reports())
    }

    @Test
    fun offersNoOtherVaultIfTheAccountCannotBeUpdated() {
        above(open(request())).get().unlock()
        dart.answer("loginCheck", "known", "message" to "reason")
        assertTrue(shows("reason"))
        assertTrue(shows(R.string.save_retry))
        assertFalse(shows(R.string.save_other_vault))
    }

    @Test
    fun theLockHidesTheEntry() {
        val below = open(request())
        val above = above(below)
        above.get().unlock()
        isKnown()
        app.saves.lock()
        leave(above, below)
        assertNull(question)
        assertTrue(shows(below, R.string.save_locked))
        assertFalse(views(below).any { it.text.toString() == "Shop" })
    }

    /** AuthPass can start without a vault. The one here is still open. */
    @Test
    fun theLockOfAuthPassDoesNotMatterHere() {
        val above = above(open(request()))
        above.get().unlock()
        isKnown()
        startAuthPass()
        authPass.tell("open", false)
        assertTrue(shows("Shop"))
        assertEquals(0, dart.calls.size)
    }

    /** Only AuthPass can tell whether it has the new password. */
    @Test
    fun looksInAuthPassIfItOpenedDuringAnUpdate() {
        val below = open(request())
        val above = above(below)
        above.get().unlock()
        isKnown()
        click(R.string.save_update)
        startAuthPass(visible = true)
        authPass.tell("open", true)
        authPass.calls.clear()
        dart.answer("loginUpdate", "saved")
        leave(above, below)
        val check = authPass.answer("loginCheck", "same")!!
        assertEquals("1", check["vault"])
        // AuthPass can have read the vault before that.
        assertEquals(true, check["load"])
        assertTrue(views(below).any { it.text.toString() == "Saved to Personal" })
    }

    /** Back is ignored during a write, but has to work for the list of vaults. */
    @Test
    fun backWorksAgainAfterAFailedWrite() {
        val above = above(open(request()))
        val before = topBack(above)
        above.get().unlock()
        dart.isNew(personal)
        assertFalse(above.get().back)
        if (Build.VERSION.SDK_INT >= 33) assertNotSame(before, topBack(above))
        dart.answer("loginSave", "failed", "message" to "reason")
        click(R.string.save_other_vault)
        assertNull(question)
        assertTrue(above.get().back)
        assertSame(before, topBack(above))
    }

    /** What Android calls for Back since Android 13. */
    private fun topBack(window: ActivityController<TestedWindow>): Any? {
        if (Build.VERSION.SDK_INT < 33) return null
        val dispatcher: Any = ReflectionHelpers.getField(window.get().onBackInvokedDispatcher, "mActualDispatcher")
        return ReflectionHelpers.callInstanceMethod(dispatcher, "getTopCallback")
    }

    @Test
    fun givingUpClosesBothWindows() {
        val save = request(username = null)
        val below = open(save)
        val above = above(below)
        above.get().unlock()
        dart.isNew(personal)
        @Suppress("DEPRECATION")
        question!!.onBackPressed()
        assertTrue(above.get().isFinishing)
        assertTrue(below.get().isFinishing)
        assertNull(app.saves.find(save.token))
        assertEquals(emptyList<Boolean>(), reports())
    }

    @Test
    fun nobodyCanTakeBackAWrite() {
        val above = above(open(request()))
        above.get().unlock()
        dart.isNew(personal)
        @Suppress("DEPRECATION")
        question!!.onBackPressed()
        assertFalse(above.get().isFinishing)
        dart.answer("loginSave", "failed", "message" to "reason")
        assertTrue(shows("reason"))
    }

    // The lock

    @Test
    fun locksDuringAQuestionAndAsksAgain() {
        val below = open(request(username = null))
        val above = above(below)
        above.get().unlock()
        dart.isNew(personal)
        views().filterIsInstance<EditText>().single().setText("an")
        // Typing counts, the default is five minutes.
        idle(299)
        views().filterIsInstance<EditText>().single().setText("ann")
        idle(299)
        assertFalse(above.get().isFinishing)
        idle(2)
        leave(above, below)
        assertNull(question)
        assertTrue(shows(below, R.string.save_locked))
        assertNull(started(below.get()))
        below.get().findViewById<View>(android.R.id.content).let(::texts)
            .single { it.text == app.getString(R.string.save_unlock) }.performClick()
        above(below).get().unlock()
        dart.isNew(personal)
        assertEquals("ann", views().filterIsInstance<EditText>().single().text.toString())
    }

    /** The names of vaults are only for the owner of the phone. */
    @Test
    fun theLockAlsoHidesTheNamesOfVaults() {
        val below = open(request())
        val above = above(below)
        above.get().unlock()
        dart.isNew(personal, work)
        app.sendBroadcast(Intent(Intent.ACTION_SCREEN_OFF))
        idle(0)
        leave(above, below)
        assertFalse(views(below).any { it.text.toString() == "Personal" })
        assertTrue(shows(below, R.string.save_locked))
    }

    @Test
    fun neverLocksInTheMiddleOfAWrite() {
        val below = open(request())
        val above = above(below)
        above.get().unlock()
        dart.isNew(personal)
        app.sendBroadcast(Intent(Intent.ACTION_SCREEN_OFF))
        idle(0)
        assertFalse(above.get().isFinishing)
        dart.answer("loginSave", "saved")
        leave(above, below)
        assertTrue(views(below).any { it.text.toString() == "Saved to Personal" })
        assertEquals(emptyList<Boolean>(), reports())
    }

    @Test
    fun locksAfterAWriteThatTookLongerThanTheTime() {
        val below = open(request())
        val above = above(below)
        above.get().unlock()
        dart.isNew(personal)
        idle(299)
        idle(0)
        // Dart answers within five minutes, or it counts as failed.
        assertFalse(above.get().isFinishing)
        idle(2)
        leave(above, below)
        assertTrue(shows(below, R.string.save_error))
        assertFalse(app.vaultSaving)
    }

    @Test
    fun locksAtOnceIfTheSettingsSaySo() {
        startAuthPass()
        authPass.tell("setTimeouts", mapOf("idle" to 0, "reuse" to 0))
        val below = open(request())
        val above = above(below)
        // Nothing is open yet. The user can look for a key file in another app.
        above.pause().stop()
        assertFalse(above.get().isFinishing)
        above.restart().resume()
        above.get().unlock()
        dart.isNew(personal, work)
        idle(600)
        assertFalse(above.get().isFinishing)
        above.pause().stop()
        assertTrue(above.get().isFinishing)
    }

    @Test
    fun anAnswerThatComesAfterTheLockDoesNothing() {
        val below = open(request())
        val above = above(below)
        above.get().unlock()
        val late = dart.calls.single()
        dart.calls.clear()
        above.get().lock()
        leave(above, below)
        // Asking would name them.
        dart.reply(late, "new", "vaults" to listOf(personal, work))
        assertEquals(0, dart.calls.size)
        assertTrue(shows(below, R.string.save_locked))
    }

    /** Whether the storage has it is unknown. */
    @Test
    fun androidClosesTheWindowInTheMiddleOfAWrite() {
        val below = open(request())
        val above = above(below)
        above.get().unlock()
        dart.isNew(personal)
        above.get().finish()
        leave(above, below)
        assertTrue(app.vaultSaving)
        idle(11)
        assertFalse(app.vaultSaving)
        assertTrue(shows(below, R.string.save_error))
        assertTrue(shows(below, R.string.save_retry))
    }

    // AuthPass opens a vault meanwhile

    @Test
    fun authPassTakesOverAQuestion() {
        startAuthPass()
        val save = request()
        val below = open(save)
        val above = above(below)
        above.get().unlock()
        dart.isNew(personal, work)
        val question = views().single { it.text.toString() == "Work" }
        app.foreground(authPass.engine, true)
        authPass.tell("open", true)
        question.performClick()
        assertTrue(above.get().isFinishing)
        assertEquals(0, dart.calls.size)
        // "Work" isn't open there, and nobody else may choose.
        authPass.isNew(personal)
        assertEquals(0, authPass.calls.size)
        assertTrue(save.step is SaveStep.AskVault)
    }

    /** Both can be on the screen at once. */
    @Test
    fun authPassNeverInterruptsSomebodyWhoTypesAMasterPassword() {
        startAuthPass()
        val save = request()
        val above = above(open(save))
        app.foreground(authPass.engine, true)
        authPass.tell("open", true)
        assertFalse(above.get().isFinishing)
        assertNull(shadowOf(app).nextStartedActivity)
        above.get().unlock()
        assertTrue(above.get().isFinishing)
        assertEquals(0, dart.calls.size)
        authPass.isNew(personal)
        authPass.answer("loginSave", "saved")
        assertTrue(save.step is SaveStep.Done)
    }

    private fun writeWhileAuthPassOpens(): PendingSave {
        startAuthPass()
        val save = request()
        val above = above(open(save))
        above.get().unlock()
        dart.isNew(personal)
        app.foreground(authPass.engine, true)
        authPass.tell("open", true)
        dart.answer("loginSave", "saved")
        assertTrue(above.get().isFinishing)
        // Not before AuthPass was asked.
        assertSame(SaveStep.Working, save.step)
        return save
    }

    @Test
    fun savesAgainIfAuthPassHasAnOldCopy() {
        val save = writeWhileAuthPassOpens()
        assertEquals("1", authPass.isNew(personal, work, open = true)!!["vault"])
        // It loads the current file and finds the login.
        assertEquals("1", authPass.answer("loginSave", "same", "message" to "already there")!!["vault"])
        assertEquals("Saved to Personal", (save.step as SaveStep.Done).message)
    }

    @Test
    fun authPassKnowsTheLoginAlready() {
        val save = writeWhileAuthPassOpens()
        authPass.answer("loginCheck", "same", "message" to "already there")
        assertEquals("Saved to Personal", (save.step as SaveStep.Done).message)
    }

    /** It would be stored twice otherwise. */
    @Test
    fun authPassOpenedOnlyAnotherVault() {
        val save = writeWhileAuthPassOpens()
        authPass.isNew(work, open = false)
        assertEquals(0, authPass.calls.size)
        assertEquals("Saved to Personal", (save.step as SaveStep.Done).message)
    }

    @Test
    fun authPassCannotWriteTheVaultNow() {
        val save = writeWhileAuthPassOpens()
        authPass.isNew(work, open = true)
        assertEquals(0, authPass.calls.size)
        assertTrue((save.step as SaveStep.Failed).retry)
        save.retry()
        assertEquals("1", authPass.isNew(personal, work, open = true)!!["vault"])
        authPass.answer("loginSave", "same", "message" to "already there")
        assertTrue(save.step is SaveStep.Done)
    }

    /** Personal has it already. */
    @Test
    fun offersNoOtherVaultOnceTheLoginWasStored() {
        val save = writeWhileAuthPassOpens()
        authPass.isNew(work, mapOf("id" to "3", "name" to "Family"), open = true)
        val step = save.step as SaveStep.Failed
        assertTrue(step.retry)
        assertFalse(step.otherVault)
    }

    /** The one with the wrong vault can't tell whether AuthPass removed the login. */
    @Test
    fun aNewWindowLooksIntoTheVaultThatHasTheLogin() {
        val save = writeWhileAuthPassOpens()
        authPass.isNew(work, open = true)
        app.foreground(authPass.engine, false)
        authPass.tell("open", false)
        save.retry()
        val above = above(open(save))
        above.get().unlock()
        assertEquals("1", dart.isNew(work, open = false)!!["vault"])
        assertEquals(1, above.get().missing)
        assertNull(question)
        above.get().unlock()
        dart.answer("loginCheck", "same", "message" to "already there")
        assertTrue(shows("Saved to Personal"))
    }

    @Test
    fun waitsForAuthPassThatHasNoVaultYet() {
        startAuthPass()
        val save = request()
        above(open(save)).get().unlock()
        dart.isNew(personal)
        app.foreground(authPass.engine, true)
        dart.answer("loginSave", "saved")
        assertTrue((save.step as SaveStep.Failed).closed)
        authPass.tell("open", true)
        val check = authPass.answer("loginCheck", "same")!!
        assertEquals("1", check["vault"])
        // AuthPass can have read the vault before that.
        assertEquals(true, check["load"])
        assertEquals("Saved to Personal", (save.step as SaveStep.Done).message)
    }

    // Several at once

    @Test
    fun twoWindowsWriteOneAfterTheOther() {
        val first = above(open(request()))
        first.get().unlock()
        dart.isNew(personal)
        val writing = dart.calls.single()
        dart.calls.clear()
        val other = Dart()
        TestedWindow.engine = other.engine
        val second = request(username = "ben")
        // It has to wait, so there is nothing to unlock yet.
        assertSame(SaveStep.Working, second.step)
        val below = open(second)
        assertNull(started(below.get()))
        dart.reply(writing, "saved")
        above(below).get().unlock()
        other.isNew(personal)
        other.answer("loginSave", "saved")
        assertTrue(second.step is SaveStep.Done)
    }

    // Who may open it

    @Test
    fun onlyAuthPassCanOpenTheWindow() {
        val info = app.packageManager.getActivityInfo(
            android.content.ComponentName(app, SaveUnlockActivity::class.java), 0)
        assertFalse(info.exported)
        assertNull(info.taskAffinity)
    }
}
