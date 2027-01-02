package design.codeux.authpass

import android.app.Activity
import android.app.Application
import android.app.KeyguardManager
import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.credentials.CredentialManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import android.widget.Toast
import design.codeux.autofill_service.AutofillDelegate
import design.codeux.autofill_service.AutofillDelegateProvider
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference
import java.security.SecureRandom
import java.util.UUID

internal const val TAG = "AuthPassPopup"
private const val WINDOW_MS = 60_000L

// Issued once after setResult. A newer request or revocation before the
// fragment detaches must not resurrect the previous picker.
internal class PickerGrant(private val generation: Int, val expires: Long) {
    private var revoked = false
    fun revoke() { revoked = true }
    fun accepts(current: Int, time: Long, foreground: Boolean, launchers: Int) =
        !revoked && generation == current && time < expires && !foreground && launchers <= 1
}

internal fun FlutterEngine.popupChannel() =
    MethodChannel(dartExecutor.binaryMessenger, "app.authpass/popup/v1")

private class RetainedPicker(val engine: FlutterEngine, val channel: MethodChannel)

/** The form belongs to another website than the page around it.
 * AutoFill rule: embedded-forms (docs/autofill/rules.md) */
internal val Map<*, *>?.isRefused get() = this?.get("refused") == true

internal class Menu(
    val id: Int, val plan: PopupPlan, val data: Map<*, *>, val labels: List<String>,
    val next: NextLogin? = null,
) {
    // The dropdown may only show the target of this request. Other saved
    // destinations stay in the private search activity.
    // For an app this includes logins which are only allowed there, and not linked.
    val rows = listOfNotNull(next?.let {
        PopupRow(data["continue"] as String, R.drawable.ic_logo, data["target"] as String)
    }) + labels.map {
        PopupRow(it, R.drawable.ic_logo, data["target"] as String)
    } + PopupRow(data["search"] as String, R.drawable.popup_search)
    val tokens = rows.map { "authpass-popup:" + UUID.randomUUID() }

    /** What [ShownRows] needs. Search has no login. */
    val logins: Map<String, String?>
        get() {
            val hashes = (data["logins"] as List<*>).map { it as String }
            require(hashes.size == labels.size)
            return tokens.zip(listOfNotNull(next?.login) + hashes + null).toMap()
        }

    /** The login of a row, as [AppPermissions] knows it. Null for a website, and
     * for a login which can't be allowed. */
    fun permit(index: Int) = (data["permits"] as? List<*>)?.getOrNull(index) as? String

    fun verified(index: Int) = plan.isSavedIn((data["addresses"] as? List<*>)?.getOrNull(index))

    var revision = 0
    var selecting = false
    var consumed = false
}

// All access is on the main looper. The AutofillService can be unbound between
// offering a row and redeeming it, so it must not own the active menu.
class PopupApplication : Application(), MainActivity.EngineObserver, AutofillDelegateProvider {
    private val supported get() = Build.VERSION.SDK_INT >= 31
    override val autofillDelegate: AutofillDelegate?
        get() = if (supported) PopupService(this) else null

    internal val handler = Handler(Looper.getMainLooper())
    internal val passkeySession = PasskeySession(handler)

    /** Who may name a website when asking for a passkey. Do not use this list for
     * passwords, because it has apps that are not browsers. */
    internal val passkeyApps by lazy {
        resources.openRawResource(R.raw.passkey_apps).bufferedReader().use { it.readText() }
    }

    /** Changes whenever a vault may have been saved by someone else. */
    internal var vaultVersion = 0
        private set
    private val lookupBudget = LookupBudget()
    private var owner = WeakReference<FlutterEngine>(null)
    private val launchers = mutableMapOf<FlutterEngine, LauncherLock>()
    private val settings by lazy { getSharedPreferences("vault_timeouts", MODE_PRIVATE) }
    internal val permissions by lazy { AppPermissions(this) }

    /** Logins that somebody wants to save. */
    internal val saves by lazy { PendingSaves(this, getSharedPreferences("pending_saves", MODE_PRIVATE)) }
    internal val previews get() = settings.getBoolean("previews", false)

    /** Suggestions in the keyboard instead of the dropdown. */
    internal val inline get() = settings.getBoolean("inline", false)

    /** The setting of AuthPass, as Dart last told it. Protected until then. */
    internal val allowScreenshots get() = settings.getBoolean("allowScreenshots", false)

    /** Off until somebody turns it on. If nothing is stored, nobody chose yet. */
    internal val offerSave get() = settings.getBoolean("offerSave", false)
    private var policy = LockPolicy()
    internal val lockPolicy get() = policy
    private val launcherLock get() = launchers[owner.get()]
    private var launcherChannel: MethodChannel? = null
    private var pendingGrant: PickerGrant? = null
    private var picker: RetainedPicker? = null
    private val channel get() = picker?.channel ?: launcherChannel
    private var foreground = false
    private var open = false
    private var deadline = 0L
    private var sequence = 0
    internal var menu: Menu? = null
        private set
    internal var selection = WeakReference<Activity>(null)
    internal var unlock: UnlockOffer? = null
        private set

    /** Outlives the menu, the unlock offer and the open vault. */
    internal val shownRows = ShownRows<PopupPlan>()
    internal val split = SplitLogins(this)

    /** Makes the hashes in [shownRows] useless outside of this process. */
    internal val loginKey by lazy { ByteArray(32).also(SecureRandom()::nextBytes) }
    private var menuExpiry: MenuExpiry? = null
    private val expire = Runnable { invalidate() }
    // Independent of the menu timeout, even when there are no more requests.
    private val release = Runnable { revoke() }

    override fun onCreate() {
        super.onCreate()
        if (!supported) return
        policy = LockPolicy(
            settings.getInt("idle", policy.idle),
            settings.getInt("reuse", policy.reuse),
        )
        registerReceiver(object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                revoke()
                shownRows.forgetLogins()
                split.clear()
                passkeySession.closeWindow()
                saves.lock()
                launchers.values.forEach { it.lock() }
            }
        }, IntentFilter(Intent.ACTION_SCREEN_OFF))
    }

    override fun attach(engine: FlutterEngine, launcher: Boolean) {
        if (!supported) return
        Log.i(TAG, if (launcher) "launcher" else "picker")
    }

    override fun launcher(engine: FlutterEngine, activity: MainActivity) {
        if (!supported) return
        revoke()
        val messenger = engine.popupChannel()
        val guard = LauncherLock(activity, messenger, handler, { policy }) {
            revoke()
            // AuthPass keeps a vault with unsaved edits open behind its lock.
            saves.vaultClosed()
        }
        launchers[engine] = guard
        if (launchers.size == 1) {
            owner = WeakReference(engine)
            launcherChannel = messenger
        }
        messenger.setMethodCallHandler { call, result ->
            when (call.method) {
                "session" -> return@setMethodCallHandler result.success("launcher")
                "previews" -> return@setMethodCallHandler result.success(previews)
                "inline" -> return@setMethodCallHandler result.success(inline)
                "passkeyStatus" -> return@setMethodCallHandler result.success(passkeyStatus())
                "passkeySettings" -> return@setMethodCallHandler result.success(openPasskeySettings(activity))
                // Null if nobody chose yet.
                "offerSave" -> return@setMethodCallHandler result.success(
                    if (settings.contains("offerSave")) offerSave else null)
                "setPreviews", "setInline", "setOfferSave" -> {
                    val enabled = call.arguments as? Boolean
                    if (guard.locked || enabled == null) return@setMethodCallHandler result.success(false)
                    invalidate()
                    if (call.method == "setOfferSave" && !enabled) split.clear()
                    val key = when (call.method) {
                        "setInline" -> "inline"
                        "setOfferSave" -> "offerSave"
                        else -> "previews"
                    }
                    settings.edit().putBoolean(key, enabled).apply()
                    return@setMethodCallHandler result.success(true)
                }
                // Dart already stored it, so this also counts while AuthPass is locked.
                "allowScreenshots" -> (call.arguments as? Boolean)?.let {
                    settings.edit().putBoolean("allowScreenshots", it).apply()
                }
                // Dart asks once somebody opened AuthPass and unlocked a vault.
                "lostLogins" -> {
                    result.success(saves.lost().map { mapOf("id" to it.id, "time" to it.time, "saved" to it.saved) })
                    bringSaveBack()
                    return@setMethodCallHandler
                }
                "forgetLostLogins" -> saves.forget((call.arguments as? List<*>).orEmpty().filterIsInstance<String>())
                "allowedApps" -> return@setMethodCallHandler result.success(permissions.apps())
                "removeAllowedApp" -> {
                    val app = call.arguments as? String
                    if (guard.locked || app == null) return@setMethodCallHandler result.success(false)
                    // The current rows may be for a login which was only allowed.
                    invalidate()
                    split.clear()
                    permissions.remove(app)
                    return@setMethodCallHandler result.success(true)
                }
                "timeouts" -> return@setMethodCallHandler result.success(
                    mapOf("idle" to policy.idle, "reuse" to policy.reuse,
                        "idleOptions" to LockPolicy.idleOptions, "reuseOptions" to LockPolicy.reuseOptions)
                )
                "setTimeouts" -> {
                    val idle = call.argument<Int>("idle")
                    val reuse = call.argument<Int>("reuse")
                    if (guard.locked || idle == null || reuse == null ||
                        idle !in LockPolicy.idleOptions || reuse !in LockPolicy.reuseOptions) {
                        return@setMethodCallHandler result.success(false)
                    }
                    revoke()
                    // Only what somebody chose, so that the other one follows the default.
                    settings.edit().apply {
                        if (idle != policy.idle) putInt("idle", idle)
                        if (reuse != policy.reuse) putInt("reuse", reuse)
                    }.apply()
                    policy = LockPolicy(idle, reuse)
                    launchers.values.forEach { it.checkDeadline() }
                    enableLauncher(guard)
                    return@setMethodCallHandler result.success(true)
                }
                "userEdit" -> guard.input()
                "pickingFile" -> guard.pickingFile = call.arguments == true
                "resumeDrafts" -> {
                    val ok = unlocked() && guard.resumeDrafts(call.arguments as? Int)
                    result.success(ok)
                    if (ok) {
                        enableLauncher(guard)
                        bringSaveBack()
                    }
                    return@setMethodCallHandler
                }
                "open" -> {
                    if (call.arguments == true) vaultVersion++
                    guard.files(call.arguments == true)
                    if (call.arguments != true || picker != null) revoke()
                    if (call.arguments == true) {
                        if (unlocked()) enableLauncher(guard) else guard.lock()
                        bringSaveBack()
                    } else {
                        saves.vaultClosed()
                    }
                }
                "invalidate" -> {
                    // A separate unlocked engine may still have the old list
                    // of eligible vaults, even if the launcher kept one open.
                    passkeySession.release()
                    if (picker != null) revoke() else invalidate()
                }
                else -> return@setMethodCallHandler result.notImplemented()
            }
            result.success(null)
        }
    }

    /** Null where Android has no passkey providers. */
    private fun passkeyStatus(): Boolean? {
        if (Build.VERSION.SDK_INT < 34) return null
        val manager = getSystemService(CredentialManager::class.java) ?: return null
        return manager.isEnabledCredentialProviderService(ComponentName(this, PasskeyService::class.java))
    }

    private fun openPasskeySettings(activity: Activity): Boolean {
        if (Build.VERSION.SDK_INT < 34) return false
        return try {
            activity.startActivity(Intent(Settings.ACTION_CREDENTIAL_PROVIDER, Uri.parse("package:$packageName")))
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }

    private fun enableLauncher(guard: LauncherLock) {
        if (foreground && guard === launcherLock && guard.eligible && unlocked() && launchers.size == 1) {
            open = policy.allowsReuse
            deadline = Long.MAX_VALUE
        }
    }

    override fun input(engine: FlutterEngine?) {
        launchers[engine]?.input()
    }

    override fun blocksBack(engine: FlutterEngine?) = launchers[engine]?.blocksBack == true

    override fun foreground(engine: FlutterEngine?, visible: Boolean) {
        val guard = launchers[engine] ?: return
        guard.foreground(visible)
        if (engine !== owner.get()) return
        foreground = visible
        if (visible) {
            pendingGrant?.revoke()
            if (picker != null) revoke()
            enableLauncher(guard)
            return
        }
        if (!open || picker != null) return
        if (!available()) return revoke()
        deadline = policy.reuseDeadline(SystemClock.elapsedRealtime(), guard.deadline)
        if (menuExpiry?.shorten(deadline) == true) {
            handler.removeCallbacks(expire)
            handler.postDelayed(expire, deadline - SystemClock.elapsedRealtime())
        }
    }

    override fun detach(engine: FlutterEngine) {
        launchers.remove(engine)?.dispose()
        if (owner.get() !== engine) return
        revoke()
        val save = vaultSave?.takeIf { it.channel === launcherChannel }
        launcherChannel = null
        owner.clear()
        foreground = false
        save?.stop()
        saves.vaultClosed()
    }

    internal fun unlockState(id: Int): UnlockState {
        if (sequence != id || !getSystemService(PowerManager::class.java).isInteractive) {
            return UnlockState.BLOCKED
        }
        val keyguard = getSystemService(KeyguardManager::class.java)
        // A work profile can be locked even while the screen is unlocked.
        return when {
            keyguard.isDeviceLocked -> UnlockState.BLOCKED
            keyguard.isKeyguardLocked -> UnlockState.KEYGUARD
            else -> UnlockState.READY
        }
    }

    private fun unlocked() = unlockState(sequence) == UnlockState.READY

    internal fun deviceUnlocked() = unlocked()

    /** The open vault, under the same limits as for passwords. A passkey
     * request leaves the password menu alone, a site can make both at once. */
    internal fun passkeyChannel(): MethodChannel? = if (available()) channel else null

    // A replaced window can still be saving, so this is not the session's window.
    private class VaultSave(val owner: Any, val channel: MethodChannel, val stop: () -> Unit)

    private var vaultSave: VaultSave? = null
    internal val vaultSaving get() = vaultSave != null

    /** [owner] is a window or one of the [saves]. */
    internal fun beginVaultSave(owner: Any, channel: MethodChannel, stop: () -> Unit) {
        vaultSave = VaultSave(owner, channel, stop)
    }

    /** The engine of this window is gone. Storage may still finish what it was
     * given, so leave it a moment before anyone else opens the vault. */
    internal fun vaultSaveLost(owner: Any) {
        val save = vaultSave?.takeIf { it.owner === owner } ?: return
        handler.postDelayed({ save.stop() }, 10_000)
    }

    /** Whoever opened a vault before this has an old copy of it. */
    internal fun endVaultSave(owner: Any) {
        if (vaultSave?.owner === owner) vaultSave = null
        vaultVersion++
        passkeySession.release()
        if (picker != null) revoke() else invalidate()
        saves.next()
    }

    /** The vaults which are open in the app itself, to read or write them. */
    internal fun openVault(): MethodChannel? =
        launcherChannel?.takeIf { launchers.size == 1 && launcherLock?.eligible == true }

    /** Never while AuthPass is in the background, where a vault can be opened too. */
    private fun bringSaveBack() {
        if (foreground && openVault() != null) saves.bringBack()
    }

    /** Adding something to a vault reveals no secrets, so password reuse does not
     * matter here. The app's own lock does. */
    internal fun vaultWriter(asking: Any): VaultWriter {
        if (vaultSave != null && vaultSave?.owner !== asking) return VaultWriter.Nobody
        if (launchers.values.none { it.holdsVault || it.visible }) return VaultWriter.Window
        return openVault()?.let { VaultWriter.Launcher(it) } ?: VaultWriter.Nobody
    }

    private fun available() = open && (picker != null || (launchers.size == 1 && launcherLock?.eligible == true)) &&
        SystemClock.elapsedRealtime() < deadline && unlocked()

    internal fun finishUnlock(engine: FlutterEngine): PickerGrant {
        revoke()
        val now = SystemClock.elapsedRealtime()
        val cap = launcherLock?.takeIf { it.eligible }?.deadline ?: Long.MAX_VALUE
        val grant = PickerGrant(sequence, minOf(policy.pickerDeadline(now), cap))
        pendingGrant = grant
        // Watch from the result onward. File changes during the closing
        // animation must also prevent transfer, even if the vault stays open.
        engine.popupChannel().setMethodCallHandler { call, result ->
            if (call.method != "invalidate" && call.method != "open") {
                return@setMethodCallHandler result.notImplemented()
            }
            result.success(null)
            grant.revoke()
            if (picker?.engine === engine) revoke()
        }
        return grant
    }

    internal fun retain(engine: FlutterEngine, grant: PickerGrant): Boolean {
        if (pendingGrant !== grant) return false
        pendingGrant = null
        val now = SystemClock.elapsedRealtime()
        if (picker != null || !unlocked() ||
            !grant.accepts(sequence, now, foreground, launchers.size)) return false
        picker = RetainedPicker(engine, engine.popupChannel())
        deadline = grant.expires
        open = true
        // The handler would run an endless delay at once. The screen still ends it.
        if (deadline != Long.MAX_VALUE) handler.postDelayed(release, deadline - now)
        Log.i(TAG, "picker retained")
        return true
    }

    private fun releasePicker() {
        val session = picker ?: return
        picker = null
        open = false
        handler.removeCallbacks(release)
        session.channel.setMethodCallHandler(null)
        // Let any platform channel handler finish before destroying its engine.
        handler.post {
            session.engine.destroy()
            Log.i(TAG, "picker released")
        }
    }

    private fun revoke() {
        open = false
        passkeySession.release()
        invalidate()
        releasePicker()
    }

    internal fun invalidate() {
        menu?.let { channel?.invokeMethod("cancel", mapOf("id" to it.id)) }
        sequence++
        pendingGrant = null
        menu = null
        menuExpiry = null
        unlock = null
        handler.removeCallbacks(expire)
        selection.get()?.finish()
        selection.clear()
    }

    internal fun endSelection() {
        selection.clear()
        val active = menu ?: return
        active.selecting = false
        // Keep the original menu available for retry, never the private results.
        if (!active.consumed && active.revision > 0) {
            channel?.invokeMethod("cancel", mapOf("id" to active.id, "revision" to active.revision))
        }
    }

    internal fun valid(id: Int) = sequence == id && available() &&
        SystemClock.elapsedRealtime() < (menuExpiry?.expires ?: 0L)

    internal fun beginLookup(id: Int, start: Long): Long? {
        val expiry = menuExpiry ?: return null
        if (!valid(id)) return null
        return lookupBudget.begin(start, expiry.expires)
    }

    internal fun begin(): Int {
        invalidate()
        if (available()) {
            val now = SystemClock.elapsedRealtime()
            val expiry = MenuExpiry(minOf(now + WINDOW_MS, deadline))
            menuExpiry = expiry
            handler.postDelayed(expire, expiry.expires - now)
        }
        return sequence
    }

    /** [login] is the hash of the login that was tapped before, if any. */
    internal fun offerUnlock(
        id: Int, plan: PopupPlan, login: String? = null, old: Boolean = false,
        next: NextLogin? = null,
    ): UnlockOffer? {
        if (sequence != id || !unlocked() || menu != null) return null
        // A timed-out lookup can still reply. Discard its Dart handles.
        channel?.invokeMethod("cancel", mapOf("id" to id))
        releasePicker()
        menuExpiry = null
        handler.removeCallbacks(expire)
        handler.postDelayed(expire, WINDOW_MS)
        return UnlockOffer(id, plan, SystemClock.elapsedRealtime() + WINDOW_MS, login, old, next).also { unlock = it }
    }

    internal fun canUnlock(offer: UnlockOffer) = unlock === offer && unlocked() &&
        SystemClock.elapsedRealtime() < offer.expires

    internal fun startUnlock(offer: UnlockOffer) {
        offer.started = true
        // Allow time to enter the master password without extending reuse.
        offer.expires = SystemClock.elapsedRealtime() + 2 * WINDOW_MS
        handler.removeCallbacks(expire)
        handler.postDelayed(expire, 2 * WINDOW_MS)
    }

    internal fun publish(value: Menu) {
        check(valid(value.id))
        menu = value
    }

    // Saving invalidates the menu. Only the success bit can return after
    // invalidation, never credentials or the private search results.
    internal fun remember(active: Menu) {
        val failure = active.data["rememberFailed"] as String
        fun failed() = Toast.makeText(this, failure, Toast.LENGTH_LONG).show()
        val messenger = channel
        if (picker != null || messenger == null || !valid(active.id) || !active.consumed ||
            active !== menu) return failed()
        messenger.invokeMethod("remember", mapOf("id" to active.id), object : MethodChannel.Result {
            override fun success(result: Any?) {
                if (result != true) failed()
            }
            override fun error(code: String, message: String?, details: Any?) = failed()
            override fun notImplemented() = failed()
        })
    }

    /** Asks for the logins of this form. The reply is the data of a [Menu]. */
    internal fun matches(id: Int, plan: PopupPlan, previews: Boolean, reply: (Map<*, *>?) -> Unit) {
        val args = mapOf("previews" to previews, "loginKey" to loginKey)
        call(id, "matches", plan.arguments(id) + args + permissions.arguments(plan), reply)
    }

    internal fun call(id: Int, method: String, args: Map<String, Any?>, reply: (Map<*, *>?) -> Unit) {
        val messenger = channel
        if (messenger == null || !valid(id)) return reply(null)
        messenger.invokeMethod(method, args, object : MethodChannel.Result {
            override fun success(result: Any?) = reply(if (valid(id)) result as? Map<*, *> else null)
            override fun error(code: String, message: String?, details: Any?) = reply(null)
            override fun notImplemented() = reply(null)
        })
    }
}
