package design.codeux.authpass

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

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
    fun browserListKeepsPackagesAndSignersTogether() {
        val apps = JSONObject(BrowserSignatures.allowlist).getJSONArray("apps")
        assertEquals(5, apps.length())
        for (index in 0 until apps.length()) {
            val info = apps.getJSONObject(index).getJSONObject("info")
            val signer = info.getJSONArray("signatures").getJSONObject(0)
            assertEquals("release", signer.getString("build"))
            assertTrue(BrowserSignatures.matches(info.getString("package_name"),
                signer.getString("cert_fingerprint_sha256")))
        }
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
    fun vaultsAreAllOrNothing() {
        val row = mapOf("id" to "a", "name" to "Private", "verified" to true)
        assertTrue(PasskeyVault.list(listOf(row))!!.single().verified)
        assertFalse(PasskeyVault.list(listOf(row - "verified"))!!.single().verified)
        assertNull(PasskeyVault.list(listOf(row, row - "name")))
        assertNull(PasskeyVault.list(null))
    }
}
