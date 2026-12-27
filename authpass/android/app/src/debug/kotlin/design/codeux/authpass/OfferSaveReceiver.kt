package design.codeux.authpass

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Turns saving logins on or off for tests on a phone, until there is a screen
 * for it. Only in debug builds, and only for adb. See
 * docs/autofill/android-save-build.md. */
class OfferSaveReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        context.getSharedPreferences("vault_timeouts", Context.MODE_PRIVATE).edit()
            .putBoolean("offerSave", intent.getBooleanExtra("on", false)).apply()
    }
}
