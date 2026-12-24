package design.codeux.authpass

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class BrowserSignaturesTest {
    @Test
    fun requiresBothPackageAndReleaseSigner() {
        val chrome = "F0:FD:6C:5B:41:0F:25:CB:25:C3:B5:33:46:C8:97:2F:AE:30:F8:EE:74:11:DF:91:04:80:AD:6B:2D:60:DB:83"
        assertTrue(BrowserSignatures.matches("com.android.chrome", chrome))
        assertFalse(BrowserSignatures.matches("org.mozilla.firefox", chrome))
        assertFalse(BrowserSignatures.matches("com.android.chrome.test", chrome))
        assertFalse(BrowserSignatures.matches("com.android.chrome", ""))
    }
}
