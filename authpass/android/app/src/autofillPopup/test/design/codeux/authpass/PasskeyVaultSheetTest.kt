package design.codeux.authpass

import android.app.Activity
import android.os.Looper
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.ImageButton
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

    @Test
    fun aMissingAccountHasNoLabel() {
        fun texts(account: String) = sheet(account).views.filterIsInstance<TextView>().map { it.text.toString() }
        val label = activity.getString(R.string.passkey_account)
        assertTrue(label in texts("mia"))
        assertFalse(label in texts(""))
    }
}
