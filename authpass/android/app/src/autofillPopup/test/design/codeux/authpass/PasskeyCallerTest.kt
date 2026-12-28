package design.codeux.authpass

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class PasskeyCallerTest {
    private val certificate = fingerprint(ByteArray(32) { it.toByte() })

    private fun links(
        relation: String = "delegate_permission/common.get_login_creds",
        namespace: String = "android_app",
        name: String = "com.example.app",
        fingerprint: String = certificate,
    ) = """[{"relation":["$relation"],"target":{"namespace":"$namespace",
        "package_name":"$name","sha256_cert_fingerprints":["AA","$fingerprint"]}}]"""

    private fun allowed(json: String) = assetLinksAllow(json, "com.example.app", setOf(certificate))

    @Test
    fun siteMustListPackageCertificateAndRelation() {
        assertTrue(allowed(links()))
        assertTrue(allowed(links(fingerprint = certificate.lowercase())))
        assertFalse(allowed(links(relation = "delegate_permission/common.handle_all_urls")))
        assertFalse(allowed(links(namespace = "web")))
        assertFalse(allowed(links(name = "com.example.other")))
        assertFalse(allowed(links(fingerprint = "00")))
    }

    @Test
    fun oneStatementMustMatchCompletely() {
        val name = links(fingerprint = "00").removeSuffix("]")
        val signer = links(name = "com.example.other").removePrefix("[")
        assertFalse(allowed("$name,$signer"))
        assertTrue(allowed("$name,${links().removePrefix("[")}"))
    }

    @Test
    fun malformedFilesAllowNothing() {
        for (json in listOf("", "{}", "[]", "<html>", "[1]", "[{}]",
            """[{"relation":"delegate_permission/common.get_login_creds","target":{}}]""")) {
            assertFalse(json, allowed(json))
        }
    }

    @Test
    fun onlyHostNamesBecomeUrls() {
        for (host in listOf("example.com", "login.example.co.uk", "xn--bcher-kva.example")) {
            assertTrue(host, isPasskeyHost(host))
        }
        for (host in listOf("", "localhost", "example.com/x", "example.com:444", "a@example.com",
            "example.com.", ".example.com", "192.168.1.1", "[::1]", "exa mple.com", "example.com#",
            "example.com?x", "Example.com", "-a.example", "bücher.example", "a".repeat(64) + ".example")) {
            assertFalse(host, isPasskeyHost(host))
        }
    }

    @Test
    fun appOriginIsUnpaddedBase64Url() {
        assertEquals("android:apk-key-hash:" + "_".repeat(42) + "8", appOrigin(ByteArray(32) { -1 }))
    }

    @Test
    fun passkeyAppsIncludeTheBrowsersTrustedWithPasswords() {
        val apps = passkeyApps()
        for (name in listOf("com.android.chrome", "org.mozilla.firefox", "com.brave.browser",
            "com.microsoft.emmx", "com.sec.android.app.sbrowser")) {
            assertTrue(name, apps.getValue(name).any { BrowserSignatures.matches(name, it) })
        }
    }

    @Test
    fun playServicesMayAskForPasskeysButIsNoBrowser() {
        val name = "com.google.android.gms"
        val signers = passkeyApps().getValue(name)
        // The first signer of Play services, which androidx.credentials compares.
        assertTrue(signers.any { BrowserSignatures.matches("com.android.chrome", it) })
        assertFalse(BrowserSignatures.known(name))
        assertFalse(signers.any { BrowserSignatures.matches(name, it) })
    }

    @Test
    fun passkeyAppsHaveOnlyReleaseSigners() {
        val signers = passkeyApps().values.flatten()
        assertTrue(signers.all { Regex("([0-9A-F]{2}:){31}[0-9A-F]{2}").matches(it) })
        // Listed as the debug signer of Chrome, but as a release of Play services.
        assertFalse(signers.any { it.startsWith("19:75:B2:F1") })
    }

    private fun passkeyApps(): Map<String, List<String>> {
        val apps = JSONObject(File("src/autofillPopup/res/raw/passkey_apps.json").readText()).getJSONArray("apps")
        val listed = (0 until apps.length()).associate { index ->
            val app = apps.getJSONObject(index)
            assertEquals("android", app.getString("type"))
            val info = app.getJSONObject("info")
            val signatures = info.getJSONArray("signatures")
            assertTrue(info.getString("package_name"), signatures.length() > 0)
            info.getString("package_name") to (0 until signatures.length()).map {
                val signature = signatures.getJSONObject(it)
                assertEquals("release", signature.getString("build"))
                signature.getString("cert_fingerprint_sha256")
            }
        }
        // androidx.credentials reads only the first entry of a package.
        assertEquals(apps.length(), listed.size)
        return listed
    }

    @Test
    fun grantIsBoundToTokenCallerSiteAndTime() {
        val grant = PasskeyGrant("com.android.chrome", "example.com", setOf("a"), 100)
        val token = grant.token
        assertTrue(grant.accepts(token, "com.android.chrome", "example.com", 99))
        assertFalse(grant.accepts(token, "com.android.chrome", "example.com", 100))
        assertFalse(grant.accepts(token, "com.android.chrome", "example.org", 99))
        assertFalse(grant.accepts(token, "com.example.app", "example.com", 99))
        assertFalse(grant.accepts(null, "com.android.chrome", "example.com", 99))
        val other = PasskeyGrant("com.android.chrome", "example.com", setOf("a"), 100)
        assertFalse(grant.accepts(other.token, "com.android.chrome", "example.com", 99))
        assertTrue(grant.verified("a"))
        assertFalse(grant.verified("b"))
    }

    @Test
    fun rowsAreAllOrNothing() {
        val row = mapOf("id" to "a", "username" to "anna", "title" to "", "verified" to true)
        assertEquals(1, PasskeyRow.list(listOf(row))!!.size)
        assertFalse(PasskeyRow.list(listOf(row - "verified"))!!.single().verified)
        assertNull(PasskeyRow.list(listOf(row, row - "id")))
        assertNull(PasskeyRow.list(listOf(row + ("username" to ""))))
        assertNull(PasskeyRow.list(null))
    }

    @Test
    fun siteComesFromTheRequest() {
        assertEquals("example.com", passkeySite("""{"rpId":"example.com"}"""))
        assertNull(passkeySite("""{"challenge":"a"}"""))
        assertNull(passkeySite("no json"))
        // Web developers use localhost, and a browser may allow underscores.
        for (site in listOf("localhost", "xn--bcher-kva.example", "my_app.example.com")) {
            assertEquals(site, passkeySite("""{"rpId":"$site"}"""))
        }
    }

    @Test
    fun siteCannotCarryAMessage() {
        for (site in listOf("", "call us now", "a.example\\nb", "\u202eelpmaxe.com", "Example.com",
            "a/b", "a".repeat(254))) {
            assertNull(site, passkeySite("""{"rpId":"$site"}"""))
        }
    }

    private fun creation(site: String, algorithms: String = """{"type":"public-key","alg":-7}""") =
        """{"rp":{"id":"$site","name":"A"},"pubKeyCredParams":[$algorithms]}"""

    @Test
    fun creationNeedsASiteThatAcceptsOurKeys() {
        assertEquals("example.com", newPasskeySite(creation("example.com")))
        assertNull(newPasskeySite(creation("call us now")))
        assertNull(newPasskeySite(creation("example.com", """{"type":"public-key","alg":-257}""")))
        assertNull(newPasskeySite(creation("example.com", "")))
        // The site of a sign-in request is not the site of a creation request.
        assertNull(newPasskeySite("""{"rpId":"example.com"}"""))
        assertNull(newPasskeySite("""{"rp":{"name":"A"},"pubKeyCredParams":[{"alg":-7}]}"""))
        assertNull(newPasskeySite("no json"))
    }

    @Test
    fun accountsCannotHideAnything() {
        fun account(name: String) = newPasskeyAccount("""{"user":{"name":${JSONObject.quote(name)}}}""")
        assertEquals("mia@example.org", account(" mia@example.org "))
        assertEquals("abcd", account("a\u202Eb\nc\u200Bd"))
        assertEquals(100, account("a".repeat(300)).length)
        // An invisible tag, and characters which consist of two.
        assertEquals("ab", account("a\uDB40\uDC41b"))
        assertEquals("\uD83D\uDD11".repeat(100), account("\uD83D\uDD11".repeat(101)))
        assertEquals("", account(""))
        assertEquals("", newPasskeyAccount("{}"))
        assertEquals("", newPasskeyAccount("no json"))
    }

    @Test
    fun vaultsAreAllOrNothing() {
        val row = mapOf("id" to "a", "name" to "Private", "verified" to true)
        assertTrue(PasskeyVault.list(listOf(row))!!.single().verified)
        assertFalse(PasskeyVault.list(listOf(row - "verified"))!!.single().verified)
        assertNull(PasskeyVault.list(listOf(row, row - "name")))
        assertNull(PasskeyVault.list(null))
    }
}
