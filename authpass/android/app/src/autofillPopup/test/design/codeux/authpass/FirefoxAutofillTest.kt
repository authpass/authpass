package design.codeux.authpass

import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test
import org.w3c.dom.Element

class FirefoxAutofillTest {
    private fun service(path: String) = DocumentBuilderFactory.newInstance()
        .newDocumentBuilder().parse(File(path)).documentElement

    private fun Element.compatibilityPackages(): Map<String, String> {
        val entries = getElementsByTagName("compatibility-package")
        return (0 until entries.length).associate { index ->
            val entry = entries.item(index) as Element
            entry.getAttribute("android:name") to entry.getAttribute("android:maxLongVersionCode")
        }
    }

    @Test
    fun onlyStableFirefoxSwitchesToNativeAutofill() {
        val plugin = service(
            "../../../deps/autofill_service/android/src/main/res/xml/service_configuration.xml"
        )
        val popup = service("src/autofillPopup/res/xml-v31/service_configuration.xml")
        val firefox = "org.mozilla.firefox"
        assertFalse(firefox in popup.compatibilityPackages())
        assertEquals(plugin.compatibilityPackages() - firefox, popup.compatibilityPackages())
        assertEquals(
            plugin.getAttribute("android:settingsActivity"),
            popup.getAttribute("android:settingsActivity")
        )
    }

    // The page of the plugin with this name is only an example.
    @Test
    fun androidOpensTheSettingsOfAuthPass() {
        val name = service("src/autofillPopup/res/xml-v31/service_configuration.xml")
            .getAttribute("android:settingsActivity")
        val aliases = service("src/main/AndroidManifest.xml").getElementsByTagName("activity-alias")
        val alias = (0 until aliases.length).map { aliases.item(it) as Element }
            .single { it.getAttribute("android:name") == name }
        assertEquals(".AutofillSettingsActivity", alias.getAttribute("android:targetActivity"))
    }
}
