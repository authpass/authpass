package design.codeux.authpass

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * Android opens this for the settings of the AutoFill service. A second
 * [MainActivity] would have an engine without the open vaults, so this only
 * brings AuthPass to the front.
 */
class AutofillSettingsActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        startActivity(
            Intent(this, MainActivity::class.java)
                .addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP
                )
                .putExtra(MainActivity.AUTOFILL_SETTINGS, true)
        )
        finish()
    }
}
