package design.codeux.authpass

import android.app.Activity
import android.app.assist.AssistStructure
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.os.Looper
import android.os.SystemClock
import android.text.InputType
import android.view.View
import android.view.ViewGroup
import android.view.autofill.AutofillManager
import android.widget.TextView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.StandardMethodCodec
import java.lang.ref.WeakReference
import java.nio.ByteBuffer
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito.mock
import org.mockito.Mockito.never
import org.mockito.Mockito.verify
import org.mockito.Mockito.`when`
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.android.controller.ActivityController
import org.robolectric.annotation.Config

private const val ROW = "authpass-popup:row"

/** The real window for a tap on an old row, with an open vault. Only Flutter is
 * replaced, so that a test decides when it answers. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = PopupApplication::class)
class OldRowWindowTest {
    private val app get() = RuntimeEnvironment.getApplication() as PopupApplication
    private val engine = mock(FlutterEngine::class.java)
    private val flutter = Flutter()

    /** Keeps every call until the test answers it. */
    private class Flutter : BinaryMessenger {
        class Call(val method: MethodCall, val reply: BinaryMessenger.BinaryReply?)

        val calls = mutableListOf<Call>()

        override fun send(channel: String, message: ByteBuffer?) = send(channel, message, null)

        override fun send(channel: String, message: ByteBuffer?, callback: BinaryMessenger.BinaryReply?) {
            message!!.rewind()
            calls += Call(StandardMethodCodec.INSTANCE.decodeMethodCall(message), callback)
        }

        override fun setMessageHandler(channel: String, handler: BinaryMessenger.BinaryMessageHandler?) = Unit

        fun answer(method: String, value: Any?) {
            val envelope = StandardMethodCodec.INSTANCE.encodeSuccessEnvelope(value)
            envelope.rewind()
            calls.single { it.method.method == method }.reply!!.reply(envelope)
        }

        fun arguments(method: String) = calls.single { it.method.method == method }.method.arguments<Map<*, *>>()!!
    }

    @Before
    fun openVault() {
        val dart = mock(DartExecutor::class.java)
        `when`(dart.binaryMessenger).thenReturn(flutter)
        `when`(engine.dartExecutor).thenReturn(dart)
        assertTrue(app.retain(engine, app.finishUnlock(engine)))
        val plan = app.popupPlan(login)!!
        app.shownRows.add(plan, mapOf(ROW to "hash"), SystemClock.elapsedRealtime())
    }

    private val login by lazy { form("app.fixture") }

    private fun form(requester: String): AssistStructure {
        val username = field("username", InputType.TYPE_CLASS_TEXT)
        val password = field(
            "password", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
        )
        val root = mock(AssistStructure.ViewNode::class.java)
        `when`(root.childCount).thenReturn(2)
        `when`(root.getChildAt(0)).thenReturn(username)
        `when`(root.getChildAt(1)).thenReturn(password)
        val window = mock(AssistStructure.WindowNode::class.java)
        `when`(window.rootViewNode).thenReturn(root)
        val structure = mock(AssistStructure::class.java)
        `when`(structure.activityComponent).thenReturn(ComponentName(requester, "$requester.Login"))
        `when`(structure.windowNodeCount).thenReturn(1)
        `when`(structure.getWindowNodeAt(0)).thenReturn(window)
        return structure
    }

    private fun field(hint: String, type: Int): AssistStructure.ViewNode {
        val id = View(app).autofillId
        val node = mock(AssistStructure.ViewNode::class.java)
        `when`(node.autofillId).thenReturn(id)
        `when`(node.autofillType).thenReturn(View.AUTOFILL_TYPE_TEXT)
        `when`(node.visibility).thenReturn(View.VISIBLE)
        `when`(node.isEnabled).thenReturn(true)
        `when`(node.autofillHints).thenReturn(arrayOf(hint))
        `when`(node.inputType).thenReturn(type)
        return node
    }

    private fun tap(form: AssistStructure = login): ActivityController<PopupSelectionActivity> {
        val intent = Intent().setData(Uri.parse(ROW))
            .putExtra(AutofillManager.EXTRA_ASSIST_STRUCTURE, form)
        return Robolectric.buildActivity(PopupSelectionActivity::class.java, intent).setup()
    }

    private fun idle(seconds: Long) = shadowOf(Looper.getMainLooper()).idleFor(seconds, TimeUnit.SECONDS)

    private fun started(activity: Activity) = shadowOf(activity).nextStartedActivity?.component?.className

    private fun assertVaultStaysOpen(activity: Activity) {
        assertNull(started(activity))
        assertNull(app.unlock)
        verify(engine, never()).destroy()
    }

    @Test
    fun unlocksWhenFlutterDoesNotAnswer() {
        val activity = tap().get()
        assertEquals("matches", flutter.calls.single().method.method)
        assertVaultStaysOpen(activity)
        idle(1)
        assertEquals(PopupUnlockActivity::class.java.name, started(activity))
        assertTrue(activity.isFinishing)
        verify(engine).destroy()
        val offer = app.unlock!!
        assertEquals("hash", offer.login)
        // The answer is too late now. It must not start a second unlock.
        flutter.answer("matches", texts)
        assertNull(app.menu)
        assertNull(started(activity))
        assertSame(offer, app.unlock)
    }

    @Test
    fun unlocksAClosedVaultAtOnce() {
        // Closes the vault that was open.
        app.finishUnlock(engine)
        val activity = tap().get()
        assertEquals(PopupUnlockActivity::class.java.name, started(activity))
        assertEquals("hash", app.unlock!!.login)
        assertTrue(activity.isFinishing)
        assertTrue(flutter.calls.isEmpty())
    }

    @Test
    fun aSecondTapLeavesTheOpenWindowAlone() {
        val first = tap().get()
        val second = tap().get()
        assertTrue(second.isFinishing)
        assertFalse(first.isFinishing)
        assertSame(first, app.selection.get())
        assertEquals("matches", flutter.calls.single().method.method)
        assertVaultStaysOpen(second)
    }

    @Test
    fun theTimeoutDoesNothingAfterBack() {
        val controller = tap()
        controller.get().finish()
        idle(2)
        assertVaultStaysOpen(controller.get())
        controller.pause().stop().destroy()
        idle(2)
        assertVaultStaysOpen(controller.get())
    }

    @Test
    fun theTimeoutLeavesANewerWindowAlone() {
        val old = tap().get()
        app.begin()
        assertTrue(old.isFinishing)
        val newer = Robolectric.buildActivity(Activity::class.java).get()
        app.selection = WeakReference(newer)
        idle(2)
        assertSame(newer, app.selection.get())
        assertVaultStaysOpen(old)
    }

    @Test
    fun fillsOnlyAfterTheQuestion() {
        val activity = tap().get()
        flutter.answer("matches", texts)
        assertEquals("hash", flutter.arguments("find")["login"])
        flutter.answer("find", mapOf("rows" to listOf(mapOf("label" to "Account", "saved" to "androidapp://app.fixture"))))
        idle(2)
        val content = activity.findViewById<ViewGroup>(android.R.id.content)
        assertTrue(texts(content).any { it.text.toString() == "Account" })
        assertEquals(listOf("matches", "find"), flutter.calls.map { it.method.method })
        assertFalse(activity.isFinishing)

        texts(content).single { it.text.toString() == "share" }.performClick()
        assertEquals(true, flutter.arguments("resolveSearch")["confirmed"])
        flutter.answer("resolveSearch", mapOf("username" to "someone", "password" to "synthetic"))
        assertEquals(Activity.RESULT_OK, shadowOf(activity).resultCode)
        assertTrue(shadowOf(activity).resultIntent.hasExtra(AutofillManager.EXTRA_AUTHENTICATION_RESULT))
    }

    @Test
    fun ignoresTheRowInAnotherForm() {
        for (other in listOf(form("app.fixture"), form("app.other"))) {
            val activity = tap(other).get()
            assertTrue(activity.isFinishing)
            assertEquals(Activity.RESULT_CANCELED, shadowOf(activity).resultCode)
            assertTrue(flutter.calls.isEmpty())
            idle(2)
            assertVaultStaysOpen(activity)
        }
    }

    private fun texts(view: View): List<TextView> = when (view) {
        is TextView -> listOf(view)
        is ViewGroup -> (0 until view.childCount).flatMap { texts(view.getChildAt(it)) }
        else -> emptyList()
    }

    /** What AndroidPopupSession sends, with the key as the text. */
    private val texts = listOf(
        "search", "clear", "hint", "empty", "refine", "claim", "website", "unknown", "title", "warning",
        "oldWarning", "requester", "destination", "share", "remember", "rememberHint",
        "shareAndRemember", "rememberFailed", "cancel"
    ).associateWith<String, Any> { it } +
        mapOf("target" to "app.fixture", "labels" to emptyList<String>(), "logins" to emptyList<String>())
}
