package design.codeux.authpass

import android.app.Activity
import android.app.ActivityManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.IntentSender
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.Window
import android.view.WindowManager
import android.window.OnBackInvokedDispatcher

private const val SCHEME = "authpass-save"

/** Only the token leaves AuthPass. The app with the form starts the window. */
internal fun Context.saveWindow(token: String): IntentSender = PendingIntent.getActivity(
    this, 0, saveIntent(token), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_ONE_SHOT,
).intentSender

/** Every window gets a task of its own. In the task of a browser, a tap on the
 * browser's icon would close it. In a common one, the first window would take the
 * others along when it closes. */
private fun Context.saveIntent(token: String) = Intent(this, SaveActivity::class.java)
    .setAction(Intent.ACTION_VIEW).setData(Uri.fromParts(SCHEME, token, null))
    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_MULTIPLE_TASK)

/** On top of AuthPass, which somebody just opened. Android can have removed the window
 * and kept its task, or never have opened it. */
internal fun Context.bringSaveWindow(token: String) {
    val task = getSystemService(ActivityManager::class.java).appTasks
        .firstOrNull { it.taskInfo?.baseIntent?.data == saveIntent(token).data }
    if (task != null) task.moveToFront() else startActivity(saveIntent(token))
}

/** English if Dart sent no [texts], because AuthPass isn't open. */
internal fun Context.saveText(texts: Map<*, *>, key: String): String =
    texts[key] as? String ?: getString(saveTexts.getValue(key))

private val saveTexts = mapOf(
    "title" to R.string.save_title,
    "saving" to R.string.save_saving,
    "saved" to R.string.save_saved,
    "no_username" to R.string.save_no_username,
    "username" to R.string.save_username,
    "store" to R.string.save_store,
    "without" to R.string.save_without,
    "vault" to R.string.save_vault,
    "failed" to R.string.save_failed,
    "retry" to R.string.save_retry,
    "other_vault" to R.string.save_other_vault,
    "copy" to R.string.save_copy,
    "copy_unavailable" to R.string.save_copy_unavailable,
    "confirm_discard" to R.string.save_confirm_discard,
    "discard" to R.string.save_discard,
    "unreadable" to R.string.save_unreadable,
    "different" to R.string.save_different,
    "closed" to R.string.save_closed,
    "locked" to R.string.save_locked,
    "unlock" to R.string.save_unlock,
    "error" to R.string.save_error,
    "lost" to R.string.save_lost,
    "late" to R.string.save_late,
    "known" to R.string.save_known,
    "several" to R.string.save_several,
    "changed" to R.string.save_changed,
    "update" to R.string.save_update,
    "undo" to R.string.save_undo,
    "edit" to R.string.save_edit,
    "undone" to R.string.save_undone,
    "undo_failed" to R.string.save_undo_failed,
    "entry" to R.string.save_entry,
    "place" to R.string.save_place,
    "website" to R.string.save_website,
    "app" to R.string.save_app,
    "close" to R.string.save_close,
    "cancel" to R.string.save_cancel,
)

/** Shows one [PendingSave] on top of the app with the form. */
class SaveActivity : Activity() {
    private val app get() = application as PopupApplication
    private var save: PendingSave? = null
    private var panel: SavePanel? = null
    val resumed get() = panel?.resumed == true

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        requestWindowFeature(Window.FEATURE_NO_TITLE)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        if (Build.VERSION.SDK_INT < 31) return finishAndRemoveTask()
        window.holdSavePanel()
        // A tap next to the window must not lose the login.
        setFinishOnTouchOutside(false)
        if (Build.VERSION.SDK_INT >= 33) {
            onBackInvokedDispatcher.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT) { panel?.requestClose() }
        }
        save = app.saves.find(intent.data?.schemeSpecificPart)
        val panel = SavePanel(this, save, unlock = { save?.openVault() }, close = ::close)
        // It was reported meanwhile, for example in the app.
        if (panel.isEmpty) return finishAndRemoveTask()
        this.panel = panel
        save?.attach(this)
        show()
    }

    // Android 12 has no callbacks for Back.
    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        panel?.requestClose()
    }

    private fun close() {
        if (save?.close() == false) return
        panel?.forgetLost()
        finishAndRemoveTask()
    }

    fun show() {
        setContentView(panel?.view() ?: return)
        panel?.report()
        unlock()
    }

    /** In this task, so that this window is there again when the vault locks. Only
     * while somebody looks, because Android refuses it from the background. */
    private fun unlock() {
        if (!resumed || save?.takeUnlock() != true) return
        startActivity(Intent(this, SaveUnlockActivity::class.java).setData(intent.data))
    }

    /** The result stays as long as somebody touches it. */
    override fun onUserInteraction() {
        super.onUserInteraction()
        panel?.report()
    }

    override fun onResume() {
        super.onResume()
        panel?.resumed = true
        unlock()
    }

    override fun onPause() {
        panel?.resumed = false
        super.onPause()
    }

    override fun onDestroy() {
        save?.detach(this, finishing = isFinishing)
        super.onDestroy()
    }
}
