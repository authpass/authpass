package design.codeux.authpass

import android.app.Activity
import android.os.Looper
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.Button
import android.widget.ImageButton
import android.widget.ScrollView
import android.widget.TextView
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** The vaults to choose from for a new passkey. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = PopupApplication::class, qualifiers = "w400dp-h800dp-xhdpi")
class PasskeyVaultSheetTest {
    private val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
    private var chosen: String? = null

    private fun sheet(
        account: String = "mia.berger@example.org",
        names: List<String> = listOf("Personal", "Family", "Garden club"),
        site: String = "accounts.birdhouse.example",
    ) = PasskeyVaultSheet(activity, site, account, names.map { PasskeyVault(it, it, false) }) {
        chosen = it.id
    }.apply { show() }

    private val PasskeyVaultSheet.views get() = window!!.decorView.all()

    private fun View.all(): List<View> =
        listOf(this) + ((this as? ViewGroup)?.let { group -> (0 until group.childCount).flatMap { group.getChildAt(it).all() } }.orEmpty())

    private fun PasskeyVaultSheet.vault(name: String) = views.single { it is Button && it.text == name }

    @Test
    fun theDialogProtectsTheAccountAndVaultNames() {
        val window = sheet().window!!
        assertTrue(window.attributes.flags and WindowManager.LayoutParams.FLAG_SECURE != 0)
        assertEquals(View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS, window.decorView.importantForAutofill)
        assertEquals(View.IMPORTANT_FOR_CONTENT_CAPTURE_NO_EXCLUDE_DESCENDANTS, window.decorView.importantForContentCapture)
    }

    @Test
    fun aTapChoosesAVault() {
        val sheet = sheet()
        assertEquals(null, chosen)
        sheet.vault("Family").performClick()
        assertEquals("Family", chosen)
        assertFalse(sheet.isShowing)
        assertFalse(activity.isFinishing)
    }

    @Test
    fun cancelLeaves() {
        sheet().views.single { it is ImageButton }.performClick()
        shadowOf(Looper.getMainLooper()).idle()
        assertEquals(null, chosen)
        assertTrue(activity.isFinishing)
    }

    private fun PasskeyVaultSheet.layOut(width: Int, height: Int) = window!!.decorView.run {
        measure(View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY))
        layout(0, 0, width, height)
    }

    private fun PasskeyVaultSheet.tapAt(x: Int, y: Int) {
        listOf(MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP).forEach {
            window!!.decorView.dispatchTouchEvent(MotionEvent.obtain(0, 0, it, x.toFloat(), y.toFloat(), 0))
        }
        shadowOf(Looper.getMainLooper()).idle()
    }

    @Test
    fun fitsAfterTurningThePhone() {
        val sheet = sheet()
        val page = sheet.views.single { it is ScrollView }
        sheet.layOut(1600, 800)
        assertEquals(960, page.width)
        assertEquals(320, page.left)
        sheet.layOut(800, 1600)
        assertEquals(800, page.width)
        assertEquals(0, page.left)
    }

    @Test
    fun onlyATapBesideTheSheetCancels() {
        val sheet = sheet()
        sheet.layOut(800, 1600)
        val page = sheet.views.single { it is ScrollView }
        assertTrue(page.top > 20)
        sheet.tapAt(400, page.top + 10)
        assertTrue(sheet.isShowing)
        sheet.tapAt(400, 10)
        assertFalse(sheet.isShowing)
        assertTrue(activity.isFinishing)
    }

    @Test
    fun aMissingAccountHasNoLabel() {
        fun texts(account: String) = sheet(account).views.filterIsInstance<TextView>().map { it.text.toString() }
        val label = activity.getString(R.string.passkey_account)
        assertTrue(label in texts("mia"))
        assertFalse(label in texts(""))
    }
}
