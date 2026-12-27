package design.codeux.authpass

import android.app.Activity
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.nio.ByteBuffer
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito.`when`
import org.mockito.Mockito.mock
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** Only one engine may write a vault, and its window must not be closed. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = PopupApplication::class)
class VaultWriterTest {
    private val app get() = RuntimeEnvironment.getApplication() as PopupApplication
    private val channel = MethodChannel(Messenger(), "unused")
    private var stopped = 0

    /** Lets a test call what the app listens to. */
    private class Messenger : BinaryMessenger {
        private val handlers = mutableMapOf<String, BinaryMessenger.BinaryMessageHandler?>()

        override fun send(channel: String, message: ByteBuffer?) = Unit
        override fun send(channel: String, message: ByteBuffer?, callback: BinaryMessenger.BinaryReply?) = Unit
        override fun setMessageHandler(channel: String, handler: BinaryMessenger.BinaryMessageHandler?) {
            handlers[channel] = handler
        }

        fun call(method: String, arguments: Any?) {
            val message = StandardMethodCodec.INSTANCE.encodeMethodCall(MethodCall(method, arguments))
            message.rewind()
            handlers["app.authpass/popup/v1"]!!.onMessage(message) {}
        }
    }

    private fun window(): Activity = Robolectric.buildActivity(Activity::class.java).get()

    private fun save(window: Activity) = app.beginVaultSave(window, channel) { stopped++ }

    private fun idle(seconds: Long) = shadowOf(Looper.getMainLooper()).idleFor(seconds, TimeUnit.SECONDS)

    @Test
    fun aNewWindowWritesWhileTheAppIsClosed() {
        assertSame(VaultWriter.Window, app.vaultWriter(window()))
    }

    @Test
    fun nobodyElseWritesDuringASave() {
        val saving = window()
        val other = window()
        save(saving)
        assertTrue(app.vaultSaving)
        assertSame(VaultWriter.Window, app.vaultWriter(saving))
        assertSame(VaultWriter.Nobody, app.vaultWriter(other))
        val version = app.vaultVersion
        app.endVaultSave(saving)
        assertFalse(app.vaultSaving)
        assertSame(VaultWriter.Window, app.vaultWriter(other))
        // Vaults which are open elsewhere are old now.
        assertTrue(app.vaultVersion > version)
    }

    @Test
    fun aLostSaveStillBlocksOthersForAMoment() {
        val saving = window()
        save(saving)
        app.vaultSaveLost(window())
        idle(20)
        assertEquals(0, stopped)
        app.vaultSaveLost(saving)
        idle(9)
        assertEquals(0, stopped)
        assertSame(VaultWriter.Nobody, app.vaultWriter(window()))
        idle(2)
        assertEquals(1, stopped)
    }

    @Test
    fun onlyTheAppWritesWhatItHasOpen() {
        val messenger = Messenger()
        val dart = mock(DartExecutor::class.java)
        `when`(dart.binaryMessenger).thenReturn(messenger)
        val engine = mock(FlutterEngine::class.java)
        `when`(engine.dartExecutor).thenReturn(dart)
        app.launcher(engine, Robolectric.buildActivity(MainActivity::class.java).get())
        // It runs, but has nothing open.
        assertSame(VaultWriter.Window, app.vaultWriter(window()))

        messenger.call("open", true)
        assertTrue(app.vaultWriter(window()) is VaultWriter.Launcher)
        save(window())
        assertSame(VaultWriter.Nobody, app.vaultWriter(window()))
    }

    class SavingActivity : VaultUnlockActivity() {
        override val session = "test"
        // Creating the window would start Flutter.
        override fun getFlutterEngine(): FlutterEngine? = null
        override fun answer(engine: FlutterEngine, missing: (String?) -> Unit) = Unit
        fun save() = beginSaving()
        val blocked get() = blocksBack()
    }

    @Test
    @Config(sdk = [31, 34])
    fun backDoesNotCloseAWindowThatSaves() {
        val activity = Robolectric.buildActivity(SavingActivity::class.java).get()
        assertFalse(activity.blocked)
        activity.save()
        assertTrue(activity.saving)
        assertTrue(activity.blocked)
        // Android calls this itself only before version 13.
        @Suppress("DEPRECATION")
        activity.onBackPressed()
        assertFalse(activity.isFinishing)
    }
}
