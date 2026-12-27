package design.codeux.authpass

import android.app.Application
import android.content.ClipboardManager
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class SecretClipboardTest {
    @Test
    fun marksWhatItCopies() {
        val context = RuntimeEnvironment.getApplication()
        SecretClipboard.copy(context, "s3cret")
        val clip = context.getSystemService(ClipboardManager::class.java).primaryClip!!
        assertEquals("s3cret", clip.getItemAt(0).text)
        // The name which the documentation gives for older versions.
        assertTrue(clip.description.extras.getBoolean("android.content.extra.IS_SENSITIVE"))
        assertTrue(clip.description.hasMimeType("text/plain"))
    }
}
