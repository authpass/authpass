package design.codeux.authpass

import android.app.Activity
import android.app.assist.AssistStructure
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.os.Looper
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
import java.nio.ByteBuffer
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertTrue
import org.junit.Before
import org.mockito.Mockito.`when`
import org.mockito.Mockito.mock
import org.robolectric.Robolectric
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.android.controller.ActivityController

/** The real windows, with an open vault. Only Flutter is replaced, so that a
 * test decides when it answers. */
abstract class PopupWindow {
    internal val app get() = RuntimeEnvironment.getApplication() as PopupApplication
    protected val engine: FlutterEngine = mock(FlutterEngine::class.java)
    protected val flutter = Flutter()

    /** Keeps every call until the test answers it. */
    protected class Flutter : BinaryMessenger {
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
    }

    protected fun form(
        requester: String, website: String? = null, hints: List<String> = listOf("username", "password"),
    ): AssistStructure {
        val fields = hints.map {
            val variation = if (it == "password") InputType.TYPE_TEXT_VARIATION_PASSWORD else 0
            field(it, InputType.TYPE_CLASS_TEXT or variation)
        }
        val root = mock(AssistStructure.ViewNode::class.java)
        `when`(root.childCount).thenReturn(fields.size)
        fields.forEachIndexed { index, field -> `when`(root.getChildAt(index)).thenReturn(field) }
        `when`(root.webDomain).thenReturn(website)
        `when`(root.webScheme).thenReturn(website?.let { "https" })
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

    protected fun tap(token: String, form: AssistStructure): ActivityController<PopupSelectionActivity> {
        val intent = Intent().setData(Uri.parse(token))
            .putExtra(AutofillManager.EXTRA_ASSIST_STRUCTURE, form)
        return Robolectric.buildActivity(PopupSelectionActivity::class.java, intent).setup()
    }

    protected fun idle(seconds: Long) = shadowOf(Looper.getMainLooper()).idleFor(seconds, TimeUnit.SECONDS)

    protected fun texts(activity: Activity) =
        texts(activity.findViewById<ViewGroup>(android.R.id.content))

    private fun texts(view: View): List<TextView> = when (view) {
        is TextView -> listOf(view)
        is ViewGroup -> (0 until view.childCount).flatMap { texts(view.getChildAt(it)) }
        else -> emptyList()
    }

    /** What AndroidPopupSession sends, with the key as the text. */
    protected val texts = listOf(
        "search", "clear", "hint", "empty", "refine", "claim", "website", "unknown", "title", "warning",
        "oldWarning", "requester", "destination", "share", "always", "alwaysHint",
        "shareAlways", "changedWarning", "rememberFailed", "cancel"
    ).associateWith<String, Any> { it } +
        mapOf("target" to "app.fixture", "labels" to emptyList<String>(), "logins" to emptyList<String>())
}
