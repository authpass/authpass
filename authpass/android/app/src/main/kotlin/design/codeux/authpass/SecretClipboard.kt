package design.codeux.authpass

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.os.PersistableBundle

/** Copies passwords and codes. Never log what is copied. */
object SecretClipboard {
    /**
     * Copies [text] and asks Android to hide it. Android 13 and later show a
     * preview of what was copied. Keyboards can look for the mark before that,
     * so it is always set.
     */
    @JvmStatic
    fun copy(context: Context, text: String) {
        val clip = ClipData.newPlainText("", text)
        clip.description.extras = PersistableBundle().apply {
            putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true)
        }
        context.getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
    }
}
