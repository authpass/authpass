package design.codeux.authpass

import android.app.Activity
import android.app.assist.AssistStructure
import android.content.Intent
import android.os.SystemClock
import android.view.autofill.AutofillManager
import java.lang.ref.WeakReference
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.Mockito.never
import org.mockito.Mockito.verify
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

private const val ROW = "authpass-popup:row"

/** A tap on an old row, with an open vault. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = PopupApplication::class)
class OldRowWindowTest : PopupWindow() {
    @Before
    fun showRow() {
        val plan = app.popupPlan(login)!!
        app.shownRows.add(plan, mapOf(ROW to "hash"), SystemClock.elapsedRealtime())
    }

    private val login by lazy { form("app.fixture") }

    private fun tap(form: AssistStructure = login) = tap(ROW, form)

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

    // AutoFill rule: embedded-forms
    @Test
    fun closesIfTheFormBelongsToAnotherWebsite() {
        val activity = tap().get()
        flutter.answer("matches", mapOf("refused" to true))
        assertTrue(activity.isFinishing)
        assertNull(app.menu)
        idle(2)
        assertVaultStaysOpen(activity)
    }

    @Test
    fun keepsTheVaultWithoutALimitUntilTheScreenTurnsOff() {
        app.getSharedPreferences("vault_timeouts", 0).edit().putInt("idle", -1).apply()
        app.onCreate()
        assertTrue(app.retain(engine, app.finishUnlock(engine)))
        idle(24 * 60 * 60)
        assertNotNull(app.passkeyChannel())
        app.sendBroadcast(Intent(Intent.ACTION_SCREEN_OFF))
        idle(1)
        assertNull(app.passkeyChannel())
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
        assertTrue(texts(activity).any { it.text.toString() == "Account" })
        assertEquals(listOf("matches", "find"), flutter.calls.map { it.method.method })
        assertFalse(activity.isFinishing)

        texts(activity).single { it.text.toString() == "share" }.performClick()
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
}
