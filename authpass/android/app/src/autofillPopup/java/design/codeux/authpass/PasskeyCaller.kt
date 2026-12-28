package design.codeux.authpass

import android.content.pm.Signature
import android.util.Log
import androidx.credentials.provider.CallingAppInfo
import org.json.JSONArray
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.Base64
import java.util.concurrent.Executors

/** What a verified caller contributes to the signature. */
internal sealed interface PasskeyProof {
    /** A trusted browser hashed its own client data and checked the site. */
    class Browser(val hash: ByteArray, val origin: String) : PasskeyProof

    /** An app the site lists. AuthPass writes the client data for it. */
    class App(val origin: String) : PasskeyProof
}

private const val LINKS_TIMEOUT_MS = 5_000
private const val LINKS_TOTAL_MS = 10_000L
private const val LINKS_LIMIT = 512 * 1024
private val hostLabel = Regex("[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?")
private val linkWorker = Executors.newCachedThreadPool()

/** Accepts only plain host names, so that nothing else can shape the URL. */
internal fun isPasskeyHost(rpId: String): Boolean {
    val labels = rpId.split('.')
    return rpId.length <= 253 && labels.size > 1 && labels.all(hostLabel::matches) &&
        !labels.last().all(Char::isDigit)
}

/** Whether a site's assetlinks.json lets this app use its credentials. */
internal fun assetLinksAllow(json: String, packageName: String, certificates: Set<String>): Boolean {
    val statements = try {
        JSONArray(json)
    } catch (_: org.json.JSONException) {
        return false
    }
    return (0 until statements.length()).any { index ->
        val statement = statements.optJSONObject(index)
        val target = statement?.optJSONObject("target")
        val relations = statement?.optJSONArray("relation")
        val listed = target?.optJSONArray("sha256_cert_fingerprints")
        relations != null && listed != null &&
            (0 until relations.length()).any {
                relations.optString(it) == "delegate_permission/common.get_login_creds"
            } &&
            target.optString("namespace") == "android_app" &&
            target.optString("package_name") == packageName &&
            (0 until listed.length()).any { listed.optString(it).uppercase() in certificates }
    }
}

internal fun sha256(signature: Signature) =
    MessageDigest.getInstance("SHA-256").digest(signature.toByteArray())

internal fun fingerprint(digest: ByteArray) = digest.joinToString(":") { "%02X".format(it) }

internal fun appOrigin(digest: ByteArray) =
    "android:apk-key-hash:" + Base64.getUrlEncoder().withoutPadding().encodeToString(digest)

private fun fetchLinks(rpId: String): String? {
    val start = System.nanoTime()
    val connection = URL("https://$rpId/.well-known/assetlinks.json").openConnection() as HttpURLConnection
    return try {
        // The file must come from the site itself.
        connection.instanceFollowRedirects = false
        connection.connectTimeout = LINKS_TIMEOUT_MS
        connection.readTimeout = LINKS_TIMEOUT_MS
        connection.useCaches = false
        if (connection.responseCode != HttpURLConnection.HTTP_OK) return null
        val bytes = connection.inputStream.use { input ->
            val buffer = java.io.ByteArrayOutputStream()
            val chunk = ByteArray(8192)
            while (true) {
                val count = input.read(chunk)
                if (count < 0) break
                buffer.write(chunk, 0, count)
                if (buffer.size() > LINKS_LIMIT) return null
                if (System.nanoTime() - start > LINKS_TOTAL_MS * 1_000_000) return null
            }
            buffer.toByteArray()
        }
        String(bytes, Charsets.UTF_8)
    } finally {
        connection.disconnect()
    }
}

/**
 * Decides who is asking. A caller that names a website has to be on the list of
 * browsers and of apps that ask for them. Chrome, for example, can leave creating
 * a passkey to Google Play services. A caller that is not listed must never be
 * treated as an ordinary app.
 */
internal fun verifyPasskeyCaller(
    caller: CallingAppInfo,
    rpId: String,
    hash: ByteArray?,
    app: PopupApplication,
    done: (PasskeyProof?) -> Unit,
) {
    fun refuse(reason: String) {
        Log.i(TAG, "passkey caller refused: $reason")
        done(null)
    }
    if (caller.isOriginPopulated()) {
        val origin = try {
            caller.getOrigin(app.passkeyApps)
        } catch (_: IllegalStateException) {
            null
        } catch (_: IllegalArgumentException) {
            null
        }
        if (origin.isNullOrEmpty()) return refuse("unknown browser")
        // The browser has checked the site, which may use related origins.
        return if (hash?.size == 32) done(PasskeyProof.Browser(hash, origin)) else refuse("no client data hash")
    }
    val signing = caller.signingInfoCompat
    val signer = signing.apkContentsSigners.singleOrNull()
    if (signer == null || signing.hasMultipleSigners) return refuse("several signers")
    if (!isPasskeyHost(rpId)) return refuse("not a host name")
    // The history holds the older certificates after a key change.
    val certificates = (signing.signingCertificateHistory + signer)
        .map { fingerprint(sha256(it)) }.toSet()
    val origin = appOrigin(sha256(signer))
    // A slow site must not keep the user waiting. Only the first answer counts.
    var answered = false
    fun answer(allowed: Boolean) {
        if (answered) return
        answered = true
        if (allowed) done(PasskeyProof.App(origin)) else refuse("not listed by the site")
    }
    app.handler.postDelayed({ answer(false) }, LINKS_TOTAL_MS)
    linkWorker.execute {
        val allowed = try {
            fetchLinks(rpId)?.let { assetLinksAllow(it, caller.packageName, certificates) } == true
        } catch (_: java.io.IOException) {
            false
        }
        app.handler.post { answer(allowed) }
    }
}
