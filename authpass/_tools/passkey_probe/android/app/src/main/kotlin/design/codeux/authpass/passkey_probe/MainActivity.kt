package design.codeux.authpass.passkey_probe

import android.app.Activity
import android.os.Bundle
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import androidx.credentials.CredentialManager

class MainActivity : Activity() {
    private val app get() = application as ProbeApplication

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val status = TextView(this)
        fun update() {
            status.text = "Synthetic data only.\nLocked: ${app.locked}"
        }
        update()
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            fitsSystemWindows = true
            addView(status)
            addView(Button(context).apply {
                text = "Choose provider"
                setOnClickListener {
                    CredentialManager.create(context).createSettingsPendingIntent().send()
                }
            })
            addView(Button(context).apply {
                text = "Lock or unlock"
                setOnClickListener {
                    app.locked = !app.locked
                    update()
                }
            })
        })
    }
}
