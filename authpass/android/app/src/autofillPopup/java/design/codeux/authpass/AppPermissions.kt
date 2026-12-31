package design.codeux.authpass

import android.content.Context
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.content.pm.SigningInfo
import java.security.SecureRandom
import java.util.Base64

private const val SETTLED_MILLIS = 5 * 60 * 1000L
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
internal class AppPermissions(
    private val context: Context,
    private val now: () -> Long = System::currentTimeMillis,
) {
    enum class State {
        NONE,
        ALLOWED,

        /** A login was allowed here, but somebody else signed the app now. */
        CHANGED
    }

    private val packages get() = context.packageManager

    // Each key is the package name and the login, separated by a space. The value
    // is the certificate and when the login was allowed. The first test builds
    // didn't store that time.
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
            val logins = logins(app)
            val allowed = logins.filterValues { it }.keys.toList()
            mapOf(
                "key" to key,
                "offered" to canAllow(plan),
                "allowed" to allowed,
                // The others are found too, but need a question.
                "unasked" to if (plan.code == null) allowed else allowed.filter { settled(app, it) },
                "changed" to changed(app, logins),
            )
        }
        return mapOf("appName" to name(app), "permission" to permission)
    }

    /** Whether to fill [plan] without a question. Asks Android each time, because
     * the app may have been replaced. */
    fun check(plan: PopupPlan, login: String?): State {
        if (plan.site != null || login == null) return State.NONE
        val app = plan.activity.packageName
        val logins = logins(app)
        return when {
            logins[login] == true ->
                if (plan.code == null || settled(app, login)) State.ALLOWED else State.NONE
            changed(app, logins) -> State.CHANGED
            else -> State.NONE
        }
    }

    /** Whether [login] was not only allowed a moment ago. One-time codes need this,
     * because a fake app could say "wrong password" and get the code with the
     * second fill. If in doubt it is false: without a time, or with one in the
     * future, because the clock was set back.
     * AutoFill rule: code-fields (docs/autofill/rules.md) */
    private fun settled(app: String, login: String): Boolean {
        val since = store.getString("$app $login", null)
            ?.substringAfter(' ', "")?.toLongOrNull() ?: return false
        return now() - since >= SETTLED_MILLIS
    }

    /** Every login that was allowed in this app, and whether it still has the
     * same certificate. That includes one which the developer replaced properly. */
    private fun logins(app: String): Map<String, Boolean> {
        renew(app)
        return stored(app).map { (key, value) ->
            key.substringAfter(' ') to packages.hasSigningCertificate(
                app, Base64.getDecoder().decode(value.substringBefore(' ')), PackageManager.CERT_INPUT_SHA256
            )
        }.toMap()
    }

    private fun stored(app: String) =
        store.all.filterKeys { it.startsWith("$app ") }.mapValues { it.value as String }

    /** Remembers the new certificate if the developer replaced it properly. The
     * old one would otherwise stay good for an app which somebody else signs with
     * it. Both have to come from one answer of Android, because the app can be
     * replaced at any time. */
    private fun renew(app: String) {
        val stored = stored(app)
        if (stored.isEmpty()) return
        val signing = signing(app) ?: return
        val current = certificate(signing) ?: return
        val old = signing.signingCertificateHistory.orEmpty().map(::encoded) - current
        val outdated = stored.filterValues { it.substringBefore(' ') in old }
        if (outdated.isEmpty()) return
        val edit = store.edit()
        outdated.forEach { (key, value) ->
            edit.putString(key, value.replaceBefore(' ', current, missingDelimiterValue = current))
        }
        edit.apply()
    }

    /** Unknown if Android hides the app. */
    private fun changed(app: String, logins: Map<String, Boolean>) =
        false in logins.values && signing(app) != null

    /** Not for an app with several signers, or one that Android hides from us. Not
     * when sharing a code either, as the permission is also for the password. */
    fun canAllow(plan: PopupPlan) = plan.site == null && plan.code == null &&
        signing(plan.activity.packageName)?.let(::certificate) != null

    fun allow(plan: PopupPlan, login: String): Boolean {
        if (plan.site != null || plan.code != null) return false
        val app = plan.activity.packageName
        val certificate = signing(app)?.let(::certificate) ?: return false
        val edit = store.edit()
        // Whoever trusts the app as it is now needs no more warnings about it.
        logins(app).filterValues { !it }.keys.forEach { edit.remove("$app $it") }
        edit.putString("$app $login", "$certificate ${now()}").apply()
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

    internal fun signer(app: String) = signing(app)?.let(::certificate)

    private fun signing(app: String) = try {
        packages.getPackageInfo(app, PackageManager.GET_SIGNING_CERTIFICATES).signingInfo
    } catch (_: PackageManager.NameNotFoundException) {
        null
    }

    private fun certificate(signing: SigningInfo): String? =
        signing.takeUnless { it.hasMultipleSigners() }?.apkContentsSigners?.singleOrNull()?.let(::encoded)

    private fun encoded(certificate: Signature) = Base64.getEncoder().encodeToString(sha256(certificate))
}
