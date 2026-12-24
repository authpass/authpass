package design.codeux.authpass

import android.app.assist.AssistStructure
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.view.View
import android.view.autofill.AutofillManager
import androidx.annotation.RequiresApi
import design.codeux.autofill_service.AutofillInputType
import design.codeux.autofill_service.WebDomain
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest

@RequiresApi(Build.VERSION_CODES.O)
class AutofillActivity : MainActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        // Legacy requests share vault exclusions with the popup picker but
        // must never register this engine as an unlocked launcher.
        MethodChannel(messenger, "app.authpass/popup/v1").setMethodCallHandler { call, result ->
            if (call.method == "session") result.success("legacy") else result.notImplemented()
        }
        MethodChannel(messenger, "app.authpass/autofill").setMethodCallHandler { call, result ->
            if (call.method == "getRequest") {
                result.success(if (isFinishing) null else request())
            } else {
                result.notImplemented()
            }
        }
    }

    // The plugin would send the result to the newest intent, even if the
    // user had selected a password for the original one. Never forward it.
    override fun onNewIntent(intent: Intent) {
        finish()
    }

    @Suppress("DEPRECATION")
    private fun request(): Map<String, Any?>? {
        val structure = intent.getParcelableExtra<AssistStructure>(
            AutofillManager.EXTRA_ASSIST_STRUCTURE
        ) ?: return null
        // Inspect the same tree the plugin will fill. Its flattened metadata
        // loses the relationship between web documents and their fields.
        val scope = inspectWebScope(
            roots = (0 until structure.windowNodeCount).asSequence().mapNotNull {
                structure.getWindowNodeAt(it).rootViewNode
            },
            children = { node -> (0 until node.childCount).asSequence().map(node::getChildAt) },
            website = { node ->
                node.webDomain?.let { host ->
                    val scheme = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) node.webScheme else null
                    WebDomain(scheme, host)
                }
            },
            isTarget = ::isFillTarget
        )
        // idPackage identifies a view resource, not the requesting activity.
        val requester = structure.activityComponent?.packageName
        return mapOf(
            "requester" to requester,
            "trustedBrowser" to (requester != null && BrowserSignatures.trusted(this, requester)),
            "webDomains" to scope.claims.map { it.toMap() },
            "webTargetsCovered" to scope.coversAllTargets
        )
    }

    // AutofillServicePlugin fills focused nodes as well as every field
    // matched by AssistStructureParser's input heuristics.
    private fun isFillTarget(node: AssistStructure.ViewNode): Boolean {
        if (node.autofillId == null) return false
        if (node.isFocused) return true
        if (node.autofillType == View.AUTOFILL_TYPE_NONE) return false
        return AutofillInputType.entries.any { type ->
            type.heuristics.any { it.predicate(node, node) }
        }
    }
}

internal data class WebScope(val claims: Set<WebDomain>, val coversAllTargets: Boolean)

// Each window starts outside any document. A website applies only to its
// own subtree. Keep all claims for the warning, even after finding a mismatch.
internal fun <T> inspectWebScope(
    roots: Sequence<T>,
    children: (T) -> Sequence<T>,
    website: (T) -> WebDomain?,
    isTarget: (T) -> Boolean
): WebScope {
    val claims = linkedSetOf<WebDomain>()
    var foundTarget = false
    var unscoped = false
    fun visit(node: T, inDocument: Boolean) {
        val claim = website(node)
        if (claim != null) claims.add(claim)
        val covered = inDocument || claim != null
        if (isTarget(node)) {
            foundTarget = true
            if (!covered) unscoped = true
        }
        children(node).forEach { visit(it, covered) }
    }
    roots.forEach { visit(it, false) }
    return WebScope(claims, claims.size == 1 && foundTarget && !unscoped)
}

internal object BrowserSignatures {
    // Early Android 8 builds take activityComponent from the requesting app
    // without checking it, so any app could pose as a trusted browser there.
    fun trusted(context: Context, requester: String): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P || requester !in release) return false
        val signers = try {
            context.packageManager.getPackageInfo(requester, PackageManager.GET_SIGNING_CERTIFICATES)
                .signingInfo?.apkContentsSigners
        } catch (_: PackageManager.NameNotFoundException) {
            return false
        } catch (_: SecurityException) {
            return false
        }
        val signer = signers?.singleOrNull() ?: return false
        val fingerprint = MessageDigest.getInstance("SHA-256").digest(signer.toByteArray())
            .joinToString(":") { "%02X".format(it) }
        return matches(requester, fingerprint)
    }

    // Release signers only, from https://www.gstatic.com/gpm-passkeys-privileged-apps/apps.json
    // Unknown browsers and certificate rotations use manual selection with confirmation.
    private val release = mapOf(
        "com.android.chrome" to "F0:FD:6C:5B:41:0F:25:CB:25:C3:B5:33:46:C8:97:2F:AE:30:F8:EE:74:11:DF:91:04:80:AD:6B:2D:60:DB:83",
        "org.mozilla.firefox" to "A7:8B:62:A5:16:5B:44:94:B2:FE:AD:9E:76:A2:80:D2:2D:93:7F:EE:62:51:AE:CE:59:94:46:B2:EA:31:9B:04",
        "com.brave.browser" to "9C:2D:B7:05:13:51:5F:DB:FB:BC:58:5B:3E:DF:3D:71:23:D4:DC:67:C9:4F:FD:30:63:61:C1:D7:9B:BF:18:AC",
        "com.microsoft.emmx" to "01:E1:99:97:10:A8:2C:27:49:B4:D5:0C:44:5D:C8:5D:67:0B:61:36:08:9D:0A:76:6A:73:82:7C:82:A1:EA:C9",
        "com.sec.android.app.sbrowser" to "34:DF:0E:7A:9F:1C:F1:89:2E:45:C0:56:B4:97:3C:D8:1C:CF:14:8A:40:50:D1:1A:EA:4A:C5:A6:5F:90:0A:42"
    )

    /** The same list in the format androidx.credentials expects. */
    val allowlist by lazy {
        release.entries.joinToString(",", "{\"apps\":[", "]}") { (name, signer) ->
            """{"type":"android","info":{"package_name":"$name","signatures":[{"build":"release","cert_fingerprint_sha256":"$signer"}]}}"""
        }
    }

    fun known(requester: String) = requester in release
    fun matches(requester: String, fingerprint: String) = release[requester] == fingerprint
}
