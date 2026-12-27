package design.codeux.authpass

import android.content.Context
import android.content.pm.PackageManager
import java.security.SecureRandom
import java.util.Base64

private const val NAME_LENGTH = 40
private val spaces = Regex("[\\p{Cc}\\p{Z}]+")
private val invisible = Regex("\\p{Cf}")

/** An app chooses its name freely. Keep it on one line, and without characters
 * that hide or reorder text, so that it can't pass for something else. */
internal fun appLabel(name: CharSequence): String? {
    val text = name.replace(spaces, " ").replace(invisible, "").trim()
    if (text.isEmpty()) return null
    if (text.codePointCount(0, text.length) <= NAME_LENGTH) return text
    return text.substring(0, text.offsetByCodePoints(0, NAME_LENGTH - 1)).trimEnd() + "…"
}

/** The logins which are always allowed in an app. They stay on this device,
 * because the settings of AuthPass aren't part of Android's backup.
 *
 * A package name doesn't prove who made an app, so every permission holds the
 * certificate too. A login is a hash of its vault and entry, which Dart makes
 * with [key]. This covers only the app's own fields, never a website. */
internal class AppPermissions(private val context: Context) {
    enum class State {
        NONE,
        ALLOWED,

        /** Allowed before, but somebody else signed the app now. */
        CHANGED
    }

    private val packages get() = context.packageManager

    // Each key is the package name and the login, separated by a space.
    private val store by lazy { context.getSharedPreferences("autofill_apps", Context.MODE_PRIVATE) }

    private val key: ByteArray by lazy {
        store.getString("key", null)?.let(Base64.getDecoder()::decode)
            ?: ByteArray(32).also {
                SecureRandom().nextBytes(it)
                store.edit().putString("key", Base64.getEncoder().encodeToString(it)).apply()
            }
    }

    /** What Dart needs to find the allowed logins, and to ask about others. */
    fun arguments(plan: PopupPlan): Map<String, Any?> {
        val app = plan.activity.packageName
        val permission = if (plan.site != null) null else {
            val logins = store.all.keys.filter { it.startsWith("$app ") }
                .map { it.substringAfter(' ') }.groupBy { check(plan, it) }
            mapOf(
                "key" to key,
                "offered" to canAllow(plan),
                "allowed" to logins[State.ALLOWED].orEmpty(),
                "changed" to logins[State.CHANGED].orEmpty(),
            )
        }
        return mapOf("appName" to name(app), "permission" to permission)
    }

    /** Asks Android each time, because the app may have been replaced. */
    fun check(plan: PopupPlan, login: String?): State {
        if (plan.site != null || login == null) return State.NONE
        val app = plan.activity.packageName
        val certificate = store.getString("$app $login", null) ?: return State.NONE
        // This also accepts a certificate which the developer replaced properly.
        val same = packages.hasSigningCertificate(
            app, Base64.getDecoder().decode(certificate), PackageManager.CERT_INPUT_SHA256
        )
        return when {
            same -> State.ALLOWED
            // Android hides the app, so nobody knows whether it changed.
            signing(app) == null -> State.NONE
            else -> State.CHANGED
        }
    }

    /** [login] was chosen after an unlock, and Dart asked no question because it
     * was allowed when the window opened. Null if there was a question, or if the
     * login is saved for this website. */
    fun accepts(plan: PopupPlan, login: String?) = login == null || check(plan, login) == State.ALLOWED

    /** Not for an app with several signers, or one that Android hides from us. */
    fun canAllow(plan: PopupPlan) = plan.site == null && certificate(plan.activity.packageName) != null

    fun allow(plan: PopupPlan, login: String): Boolean {
        if (plan.site != null) return false
        val app = plan.activity.packageName
        val certificate = certificate(app) ?: return false
        store.edit().putString("$app $login", Base64.getEncoder().encodeToString(certificate)).apply()
        return true
    }

    /** For the settings. They don't name the logins, which can be in a closed vault. */
    fun apps(): List<Map<String, String?>> =
        store.all.keys.filter { ' ' in it }.map { it.substringBefore(' ') }.distinct()
            .map { mapOf("package" to it, "name" to name(it)) }
            .sortedBy { (it["name"] ?: it["package"])!!.lowercase() }

    fun remove(app: String) {
        val edit = store.edit()
        store.all.keys.filter { it.startsWith("$app ") }.forEach(edit::remove)
        edit.apply()
    }

    /** Null if Android doesn't tell. */
    fun name(app: String): String? = try {
        appLabel(packages.getApplicationLabel(packages.getApplicationInfo(app, 0))).takeIf { it != app }
    } catch (_: PackageManager.NameNotFoundException) {
        null
    }

    private fun signing(app: String) = try {
        packages.getPackageInfo(app, PackageManager.GET_SIGNING_CERTIFICATES).signingInfo
    } catch (_: PackageManager.NameNotFoundException) {
        null
    }

    private fun certificate(app: String): ByteArray? =
        signing(app)?.takeUnless { it.hasMultipleSigners() }
            ?.apkContentsSigners?.singleOrNull()?.let(::sha256)
}
