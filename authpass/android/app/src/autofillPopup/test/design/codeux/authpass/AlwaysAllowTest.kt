package design.codeux.authpass

import android.app.Activity
import android.app.assist.AssistStructure
import android.content.ComponentName
import android.content.Context
import android.content.pm.ApplicationInfo
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.content.pm.SigningInfo
import android.os.SystemClock
import android.service.autofill.Dataset
import android.view.View
import android.view.autofill.AutofillId
import android.view.autofill.AutofillManager
import android.view.autofill.AutofillValue
import android.widget.CheckBox
import android.widget.EditText
import android.widget.TextView
import design.codeux.authpass.AppPermissions.State
import design.codeux.autofill_service.WebDomain
import java.security.MessageDigest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.Implementation
import org.robolectric.annotation.Implements
import org.robolectric.shadow.api.Shadow
import org.robolectric.shadows.ShadowApplicationPackageManager
import org.robolectric.util.ReflectionHelpers

private const val APP = "app.fixture"
private const val OTHER_APP = "app.fixture.other"
private const val LOGIN = "bG9naW4="
private const val OTHER_LOGIN = "b3RoZXI="
private const val SITE = "login.example.com"
private const val CHROME = "com.android.chrome"

private fun signature(signer: String) = Signature(signer.toByteArray())

/** Robolectric doesn't know this method. As on Android, the certificates which
 * the developer replaced properly count too. */
@Implements(className = "android.app.ApplicationPackageManager", isInAndroidSdk = false)
class SigningPackageManager : ShadowApplicationPackageManager() {
    @Implementation
    fun hasSigningCertificate(app: String, certificate: ByteArray, type: Int): Boolean {
        assertEquals(PackageManager.CERT_INPUT_SHA256, type)
        val signing = try {
            RuntimeEnvironment.getApplication().packageManager
                .getPackageInfo(app, PackageManager.GET_SIGNING_CERTIFICATES).signingInfo!!
        } catch (_: PackageManager.NameNotFoundException) {
            return false
        }
        if (signing.hasMultipleSigners()) return false
        val accepted = signing.signingCertificateHistory.orEmpty().toList() + signing.apkContentsSigners.orEmpty()
        return accepted.any {
            MessageDigest.getInstance("SHA-256").digest(it.toByteArray()).contentEquals(certificate)
        }
    }
}

/** The tests have no real browser. */
@Implements(className = "design.codeux.authpass.BrowserSignatures", isInAndroidSdk = false)
class TrustedChrome {
    @Implementation
    fun trusted(context: Context, requester: String) = requester == CHROME
}

/** Filling without a question, and everything that must still ask. */
@RunWith(RobolectricTestRunner::class)
@Config(
    sdk = [34],
    application = PopupApplication::class,
    shadows = [SigningPackageManager::class, TrustedChrome::class],
)
class AlwaysAllowTest : PopupWindow() {
    private val login by lazy { form(APP) }
    private val website by lazy { form(CHROME, SITE) }
    private val plan by lazy { app.popupPlan(login)!! }
    private val codeForm by lazy { form(APP, hints = listOf("2faAppOTPCode")) }
    private val codePlan by lazy { app.popupPlan(codeForm)!! }

    @Before
    fun installApps() {
        install(APP, "Fixture", "first")
        install(OTHER_APP, "Other fixture", "first")
    }

    private fun install(name: String, label: String, vararg signers: String, past: List<String> = emptyList()) {
        val signing = Shadow.newInstanceOf(SigningInfo::class.java)
        shadowOf(signing).setSignatures(signers.map(::signature).toTypedArray())
        // Android includes the current one.
        if (past.isNotEmpty()) {
            shadowOf(signing).setPastSigningCertificates((past + signers).map(::signature).toTypedArray())
        }
        shadowOf(app.packageManager).installPackage(PackageInfo().apply {
            packageName = name
            signingInfo = signing
            applicationInfo = ApplicationInfo().apply {
                packageName = name
                nonLocalizedLabel = label
            }
        })
    }

    /** A new request with one login, as Dart answers it. The permissions of
     * [others] follow in the same answer. */
    private fun suggest(
        form: AssistStructure = login,
        permit: String? = LOGIN,
        others: List<String> = emptyList(),
        addresses: List<List<String>> = emptyList(),
    ): String {
        flutter.calls.clear()
        val plan = app.popupPlan(form)!!
        val id = app.begin()
        app.matches(id, plan, previews = true) {}
        val data = texts +
            mapOf("permits" to listOf(permit) + others, "logins" to listOf("hash"), "addresses" to addresses)
        val menu = Menu(id, plan, data, listOf("Account"))
        app.publish(menu)
        app.shownRows.add(plan, menu.logins, SystemClock.elapsedRealtime())
        return menu.tokens.first()
    }

    private fun search(form: AssistStructure, row: Map<String, Any>): Activity {
        suggest(form)
        val activity = tap(app.menu!!.tokens.last(), form).get()
        find(activity, row)
        return activity
    }

    private fun find(activity: Activity, row: Map<String, Any>) {
        texts(activity).filterIsInstance<EditText>().single().setText("acc")
        idle(1)
        val revision = flutter.arguments("search")["revision"]!!
        flutter.answer("search", mapOf("revision" to revision, "refine" to false,
            "rows" to listOf(mapOf("label" to "Account", "saved" to "") + row)))
        var view = texts(activity).last { it.text.toString() == "Account" } as View
        while (!view.hasOnClickListeners()) view = view.parent as View
        view.performClick()
    }

    private fun shows(activity: Activity, text: String) = texts(activity).any { it.text.toString() == text }

    private fun click(activity: Activity, text: String) =
        texts(activity).single { it.text.toString() == text }.performClick()

    private fun checkbox(activity: Activity): TextView? = texts(activity).firstOrNull { it is CheckBox }

    private fun assertAsks(activity: Activity, warning: String = "warning") {
        assertTrue(shows(activity, "title"))
        assertTrue(shows(activity, warning))
        assertTrue(flutter.calls.none { it.method.method.startsWith("resolve") })
        assertFalse(activity.isFinishing)
    }

    private fun assertFills(activity: Activity, method: String) {
        flutter.answer(method, mapOf("username" to "someone", "password" to "synthetic"))
        assertEquals(Activity.RESULT_OK, shadowOf(activity).resultCode)
        assertTrue(activity.isFinishing)
    }

    private fun allowOnce() {
        val activity = tap(suggest(), login).get()
        assertAsks(activity)
        assertFalse((checkbox(activity) as CheckBox).isChecked)
        checkbox(activity)!!.performClick()
        // Nothing is allowed before the login was shared.
        assertEquals(State.NONE, app.permissions.check(plan, LOGIN))
        click(activity, "shareAlways")
        assertFills(activity, "resolve")
    }

    @Suppress("UNCHECKED_CAST")
    private fun permission() = flutter.arguments("matches")["permission"] as Map<String, Any?>

    @Test
    fun anAllowedLoginFillsWithoutAQuestion() {
        allowOnce()
        val row = suggest()
        assertEquals(listOf(LOGIN), permission()["allowed"])
        val activity = tap(row, login).get()
        assertFalse(shows(activity, "title"))
        assertFills(activity, "resolve")
    }

    @Test
    fun sharingOnceAllowsNothing() {
        val activity = tap(suggest(), login).get()
        click(activity, "share")
        assertFills(activity, "resolve")
        assertEquals(State.NONE, app.permissions.check(plan, LOGIN))
        assertAsks(tap(suggest(), login).get())
    }

    @Test
    fun cancellingAllowsNothing() {
        val activity = tap(suggest(), login).get()
        checkbox(activity)!!.performClick()
        click(activity, "cancel")
        assertTrue(activity.isFinishing)
        assertEquals(State.NONE, app.permissions.check(plan, LOGIN))
    }

    @Test
    fun anotherCertificateAsksAgain() {
        allowOnce()
        install(APP, "Fixture", "second")
        val row = suggest()
        assertEquals(emptyList<String>(), permission()["allowed"])
        assertEquals(true, permission()["changed"])
        val activity = tap(row, login).get()
        assertAsks(activity, "changedWarning")

        checkbox(activity)!!.performClick()
        click(activity, "shareAlways")
        assertFills(activity, "resolve")
        assertEquals(State.ALLOWED, app.permissions.check(plan, LOGIN))
        install(APP, "Fixture", "first")
        assertEquals(State.CHANGED, app.permissions.check(plan, LOGIN))
    }

    @Test
    fun anotherCertificateWarnsForEveryLoginUntilTheAppIsAllowed() {
        app.permissions.allow(plan, LOGIN)
        install(APP, "Fixture", "second")
        assertAsks(tap(suggest(permit = OTHER_LOGIN), login).get(), "changedWarning")
        app.permissions.allow(plan, OTHER_LOGIN)
        // The first login has to be allowed again, but there is nothing to warn of.
        assertAsks(tap(suggest(), login).get())
        assertEquals(false, permission()["changed"])
        assertEquals(listOf(OTHER_LOGIN), permission()["allowed"])
    }

    @Test
    fun theCertificateIsCheckedAtTheTap() {
        allowOnce()
        val row = suggest()
        install(APP, "Fixture", "second")
        assertAsks(tap(row, login).get(), "changedWarning")
    }

    @Test
    fun aProperlyReplacedCertificateStaysAllowed() {
        allowOnce()
        install(APP, "Fixture", "second", past = listOf("first"))
        assertFills(tap(suggest(), login).get(), "resolve")
    }

    @Test
    fun aReplacedCertificateNoLongerCounts() {
        app.permissions.allow(plan, LOGIN)
        app.permissions.allow(plan, OTHER_LOGIN)
        install(APP, "Fixture", "second", past = listOf("first"))
        assertEquals(State.ALLOWED, app.permissions.check(plan, LOGIN))
        // Somebody else has the old key.
        install(APP, "Fixture", "first")
        assertEquals(State.CHANGED, app.permissions.check(plan, LOGIN))
        assertEquals(State.CHANGED, app.permissions.check(plan, OTHER_LOGIN))
        install(APP, "Fixture", "third", past = listOf("first"))
        assertEquals(State.CHANGED, app.permissions.check(plan, LOGIN))
        // The developer can replace it again.
        install(APP, "Fixture", "third", past = listOf("first", "second"))
        assertEquals(State.ALLOWED, app.permissions.check(plan, LOGIN))
    }

    @Test
    fun onlyAProperReplacementIsRemembered() {
        app.permissions.allow(plan, LOGIN)
        install(APP, "Fixture", "second")
        assertEquals(State.CHANGED, app.permissions.check(plan, LOGIN))
        install(APP, "Fixture", "second", "first")
        assertEquals(State.CHANGED, app.permissions.check(plan, LOGIN))
        install(APP, "Fixture", "first")
        assertEquals(State.ALLOWED, app.permissions.check(plan, LOGIN))
    }

    @Test
    fun aPermissionHasToBeFiveMinutesOldForACode() {
        val minute = 60_000L
        var time = 100 * minute
        val permissions = AppPermissions(app) { time }
        fun settled(): Boolean {
            val allowed = permissions.check(codePlan, LOGIN) == State.ALLOWED
            val sent = permissions.arguments(codePlan)["permission"] as Map<*, *>
            assertEquals(if (allowed) listOf(LOGIN) else emptyList<String>(), sent["unasked"])
            return allowed
        }
        assertFalse(settled())
        permissions.allow(plan, LOGIN)
        assertFalse(settled())
        time += 5 * minute - 1
        assertFalse(settled())
        time += 1
        assertTrue(settled())
        assertEquals(State.NONE, permissions.check(codePlan, OTHER_LOGIN))

        // The clock was set back.
        time = 99 * minute
        assertFalse(settled())
        time = 105 * minute
        assertTrue(settled())

        // A new certificate keeps the time, and another one doesn't count.
        install(APP, "Fixture", "second", past = listOf("first"))
        assertTrue(settled())
        install(APP, "Fixture", "third")
        assertFalse(settled())
        permissions.allow(plan, LOGIN)
        assertFalse(settled())
    }

    @Test
    fun aPermissionWithoutATimeStillFillsButIsNeverOldEnough() {
        app.permissions.allow(plan, LOGIN)
        val store = app.getSharedPreferences("autofill_apps", Context.MODE_PRIVATE)
        val certificate = store.getString("$APP $LOGIN", null)!!.substringBefore(' ')
        store.edit().putString("$APP $LOGIN", certificate).commit()
        val permissions = AppPermissions(app) { Long.MAX_VALUE }
        assertEquals(State.ALLOWED, permissions.check(plan, LOGIN))
        assertEquals(State.NONE, permissions.check(codePlan, LOGIN))
        install(APP, "Fixture", "second", past = listOf("first"))
        assertEquals(State.ALLOWED, permissions.check(plan, LOGIN))
        assertEquals(State.NONE, permissions.check(codePlan, LOGIN))
    }

    /** What the app gets, by the id of its field. */
    private fun filled(activity: Activity): Map<AutofillId, String> {
        val dataset = shadowOf(activity).resultIntent
            .getParcelableExtra<Dataset>(AutofillManager.EXTRA_AUTHENTICATION_RESULT)!!
        val ids = ReflectionHelpers.callInstanceMethod<List<AutofillId>>(dataset, "getFieldIds")
        val values = ReflectionHelpers.callInstanceMethod<List<AutofillValue>>(dataset, "getFieldValues")
        return ids.zip(values.map { it.textValue.toString() }).toMap()
    }

    @Test
    fun aCodeIsSharedWithoutThePassword() {
        val plan = app.popupPlan(codeForm)!!
        val activity = tap(suggest(codeForm), codeForm).get()
        assertEquals(true, flutter.arguments("matches")["code"])
        assertAsks(activity)
        // Always allowing it would share the password as well.
        assertNull(checkbox(activity))
        assertFalse(app.permissions.allow(plan, LOGIN))
        click(activity, "share")
        flutter.answer("resolve", mapOf("code" to "123456", "password" to "synthetic"))
        assertEquals(Activity.RESULT_OK, shadowOf(activity).resultCode)
        assertEquals(mapOf(plan.code!! to "123456"), filled(activity))
    }

    @Test
    fun anAnswerWithoutTheCodeFillsNothing() {
        val activity = tap(suggest(codeForm), codeForm).get()
        click(activity, "share")
        flutter.answer("resolve", mapOf("username" to "someone", "password" to "synthetic"))
        assertEquals(Activity.RESULT_CANCELED, shadowOf(activity).resultCode)
        assertTrue(activity.isFinishing)
    }

    @Test
    fun aCodeAsksAgainShortlyAfterItsLoginWasAllowed() {
        allowOnce()
        assertAsks(tap(suggest(codeForm), codeForm).get())
    }

    @Test
    fun anAppWithSeveralSignersCannotBeAllowed() {
        install(APP, "Fixture", "first", "second")
        val activity = tap(suggest(), login).get()
        assertAsks(activity)
        assertNull(checkbox(activity))
        assertFalse(app.permissions.allow(plan, LOGIN))
    }

    @Test
    fun anAppWhichAndroidHidesCannotBeAllowed() {
        val hidden = form("app.hidden")
        val activity = tap(suggest(hidden), hidden).get()
        assertAsks(activity)
        assertNull(checkbox(activity))
        assertTrue(shows(activity, "app.hidden"))
    }

    @Test
    fun anotherLoginOrAppAsks() {
        allowOnce()
        assertAsks(tap(suggest(permit = OTHER_LOGIN), login).get())
        val other = form(OTHER_APP)
        assertAsks(tap(suggest(other), other).get())
    }

    @Test
    fun anOldRowAsksAlthoughItsLoginIsAllowed() {
        allowOnce()
        val row = suggest()
        val first = tap(row, login)
        assertFills(first.get(), "resolve")
        first.pause().stop().destroy()
        flutter.calls.clear()
        // The same row again, as after a wrong password.
        val activity = tap(row, login).get()
        flutter.answer("matches", texts)
        flutter.answer("find", mapOf("rows" to listOf(
            mapOf("label" to "Account", "saved" to "androidapp://$APP", "permit" to LOGIN))))
        assertAsks(activity, "oldWarning")
        assertNull(checkbox(activity))
        click(activity, "share")
        assertEquals(true, flutter.arguments("resolveSearch")["confirmed"])
        assertFills(activity, "resolveSearch")
    }

    @Test
    fun theSearchFromAnOldRowAsksToo() {
        allowOnce()
        suggest()
        val row = app.menu!!.tokens.last()
        app.begin()
        flutter.calls.clear()
        val activity = tap(row, login).get()
        flutter.answer("matches", texts)
        find(activity, mapOf("permit" to LOGIN))
        assertAsks(activity, "oldWarning")
    }

    @Test
    fun theSearchFillsAnAllowedLogin() {
        allowOnce()
        val activity = search(login, mapOf("permit" to LOGIN))
        assertFalse(shows(activity, "title"))
        assertEquals(false, flutter.arguments("resolveSearch")["confirmed"])
        assertFills(activity, "resolveSearch")
    }

    @Test
    fun theSearchAsksForOtherLogins() {
        allowOnce()
        val activity = search(login, mapOf("permit" to OTHER_LOGIN, "canRemember" to true))
        assertAsks(activity)
        checkbox(activity)!!.performClick()
        click(activity, "shareAlways")
        assertEquals(true, flutter.arguments("resolveSearch")["remember"])
        assertFills(activity, "resolveSearch")
        assertEquals(State.ALLOWED, app.permissions.check(plan, OTHER_LOGIN))
    }

    @Test
    fun aWebsiteFillsOnlyIfItIsSavedForTheLogin() {
        val addresses = "addresses" to listOf("https://other.example", "https://$SITE")
        val verified = search(website, mapOf("verified" to true, addresses))
        assertFalse(shows(verified, "title"))
        assertFills(verified, "resolveSearch")
        assertAsks(search(website, emptyMap()))
        assertAsks(search(website, mapOf(addresses)))
    }

    @Test
    fun aWrongMatchFromDartAsks() {
        for (address in listOf("https://example.com", "http://$SITE", "https://$SITE:8443", SITE)) {
            assertAsks(search(website, mapOf("verified" to true, "addresses" to listOf(address))))
        }
        assertAsks(search(website, mapOf("verified" to true)))
        // An app has no website, so nothing can match exactly.
        assertAsks(search(login, mapOf("verified" to true, "addresses" to listOf("https://$SITE"))))
    }

    @Test
    fun aWebsiteSuggestionFillsOnlyIfItsOwnAddressMatches() {
        val right = listOf("https://$SITE")
        val wrong = listOf("https://other.example")
        val fills = tap(suggest(website, permit = null, addresses = listOf(right, wrong)), website).get()
        assertFalse(shows(fills, "title"))
        assertFills(fills, "resolve")
        assertAsks(tap(suggest(website, permit = null, addresses = listOf(wrong, right)), website).get())
        assertAsks(tap(suggest(website, permit = null), website).get())
    }

    @Test
    fun aLoginWhichCannotBeAllowedNeverGetsThePermissionOfAnother() {
        allowOnce()
        val row = suggest(permit = null, others = listOf(LOGIN))
        val activity = tap(row, login).get()
        assertAsks(activity)
        assertNull(checkbox(activity))
    }

    @Test
    fun aWebsiteIsAddedToTheVaultAndNotToThePermissions() {
        // Even a wrong answer from Dart must not allow the browser.
        val row = mapOf("canRemember" to true, "permit" to LOGIN)
        val activity = search(website, row)
        assertNull(flutter.arguments("matches")["permission"])
        assertAsks(activity)
        checkbox(activity)!!.performClick()
        click(activity, "shareAlways")
        assertEquals(true, flutter.arguments("resolveSearch")["remember"])
        assertFills(activity, "resolveSearch")
        assertEquals(emptyList<Any>(), app.permissions.apps())
    }

    // AutoFill rule: names-in-suggestions
    @Test
    fun theSearchAndItsQuestionShowTheWholeUsername() {
        suggest(website)
        val activity = tap(app.menu!!.tokens.last(), website).get()
        texts(activity).filterIsInstance<EditText>().single().setText("acc")
        idle(1)
        flutter.answer("search", mapOf("revision" to flutter.arguments("search")["revision"]!!, "refine" to false,
            "rows" to listOf(mapOf("label" to "First\nSecond", "user" to "mia@one.example", "saved" to ""))))
        assertTrue(shows(activity, "First\nSecond"))
        var view = texts(activity).single { it.text.toString() == "mia@one.example" } as View
        assertEquals(View.VISIBLE, view.visibility)
        while (!view.hasOnClickListeners()) view = view.parent as View
        view.performClick()
        assertAsks(activity)
        assertTrue(shows(activity, "First\nSecond"))
        assertTrue(shows(activity, "mia@one.example"))
    }

    // AutoFill rule: names-in-suggestions
    @Test
    fun theQuestionAfterASuggestionGetsTheWholeNames() {
        val activity = tap(suggest(), login).get()
        assertAsks(activity)
        // What Android knew already, until Dart answers.
        assertTrue(shows(activity, "Account"))
        assertEquals(0, flutter.arguments("names")["index"])
        flutter.answer("names", mapOf("label" to "Whole account", "user" to "mia@one.example"))
        assertFalse(shows(activity, "Account"))
        assertTrue(shows(activity, "Whole account"))
        assertEquals(View.VISIBLE, texts(activity).single { it.text.toString() == "mia@one.example" }.visibility)
        click(activity, "share")
        assertFills(activity, "resolve")
    }

    // AutoFill rule: embedded-forms
    @Test
    fun theQuestionNamesThePageAroundAnEmbeddedForm() {
        suggest(website)
        val plan = app.popupPlan(website)!!
        val menu = Menu(app.begin(), plan, texts + mapOf("target" to "https://$SITE", "embedded" to "in page",
            "permits" to listOf(null), "logins" to listOf("hash")), listOf("Account"))
        app.publish(menu)
        app.shownRows.add(plan, menu.logins, SystemClock.elapsedRealtime())
        val activity = tap(menu.tokens.first(), website).get()
        assertAsks(activity)
        assertTrue(shows(activity, "https://$SITE"))
        assertTrue(shows(activity, "in page"))
    }

    @Test
    fun aWebsiteOfAnotherDomainHasNoCheckbox() {
        val activity = search(website, mapOf("saved" to "https://other.example"))
        assertAsks(activity)
        assertNull(checkbox(activity))
    }

    @Test
    fun aWebsiteInAnAppIsNeverAllowed() {
        assertNull(app.popupPlan(form(APP, SITE)))
        val site = PopupPlan(ComponentName(APP, "$APP.Login"), WebDomain("https", SITE), null, plan.password)
        assertTrue(app.permissions.allow(plan, LOGIN))
        assertEquals(State.NONE, app.permissions.check(site, LOGIN))
        assertFalse(app.permissions.canAllow(site))
        assertFalse(app.permissions.allow(site, OTHER_LOGIN))
    }

    @Test
    fun theUnlockWindowStoresThePermissionOnlyWithAFill() {
        assertFalse(unlockAndFill("allowed" to LOGIN))
        assertTrue(unlockAndFill())
        assertFalse(unlockAndFill("always" to LOGIN, "password" to ""))
        assertEquals(State.NONE, app.permissions.check(plan, LOGIN))
        assertTrue(unlockAndFill("always" to LOGIN))
        assertEquals(State.ALLOWED, app.permissions.check(plan, LOGIN))
    }

    @Test
    fun theUnlockWindowChecksTheCertificateBeforeItFills() {
        app.permissions.allow(plan, LOGIN)
        assertTrue(unlockAndFill("allowed" to LOGIN))
        assertFalse(unlockAndFill("allowed" to OTHER_LOGIN))
        // Dart always asks after an old row. It must not say otherwise.
        assertFalse(unlockAndFill("allowed" to LOGIN, old = true))
        assertTrue(unlockAndFill(old = true))
        install(APP, "Fixture", "second")
        assertFalse(unlockAndFill("allowed" to LOGIN))
    }

    @Test
    fun aStaleContinuationAllowsOnlyANewChoiceAfterUnlock() {
        val next = NextLogin("old", "account", true)
        val offer = app.offerUnlock(app.begin(), plan, next = next)!!
        val args = app.unlockArguments(offer)
        assertNull(args["login"])
        assertNull(args["account"])
        val activity = Robolectric.buildActivity(Activity::class.java).get()
        val values = mapOf("username" to "someone", "password" to "synthetic")
        assertFalse(activity.fillAfterUnlock(app, offer, values + ("continuation" to true)))
        assertTrue(activity.fillAfterUnlock(app, offer, values))
    }

    @Test
    fun theUnlockWindowKnowsThatTheRowWasOld() {
        val row = suggest()
        app.begin()
        app.shownRows.forgetLogins()
        tap(row, login)
        idle(1)
        val arguments = app.unlockArguments(app.unlock!!)
        assertEquals(true, arguments["old"])
        assertNull(arguments["login"])
        assertEquals(false, app.unlockArguments(offer(old = false))["old"])
    }

    private fun offer(old: Boolean) = app.offerUnlock(app.begin(), plan, old = old)!!

    /** Without the Flutter window, which can't run here. */
    private fun unlockAndFill(vararg values: Pair<String, String>, old: Boolean = false): Boolean {
        val activity = Robolectric.buildActivity(Activity::class.java).get()
        val filled = activity.fillAfterUnlock(app, offer(old),
            mapOf("username" to "someone", "password" to "synthetic") + values)
        assertEquals(if (filled) Activity.RESULT_OK else Activity.RESULT_CANCELED, shadowOf(activity).resultCode)
        return filled
    }

    @Test
    fun anotherFormIsIgnoredAlthoughItsLoginIsAllowed() {
        allowOnce()
        val activity = tap(suggest(), form(APP)).get()
        assertTrue(activity.isFinishing)
        assertEquals(Activity.RESULT_CANCELED, shadowOf(activity).resultCode)
        assertTrue(flutter.calls.none { it.method.method.startsWith("resolve") })
    }

    @Test
    fun removingAnAppAsksAgain() {
        app.permissions.allow(plan, LOGIN)
        app.permissions.allow(plan, OTHER_LOGIN)
        val other = app.popupPlan(form(OTHER_APP))!!
        app.permissions.allow(other, LOGIN)
        assertEquals(
            listOf(mapOf("package" to APP, "name" to "Fixture"),
                mapOf("package" to OTHER_APP, "name" to "Other fixture")),
            app.permissions.apps())
        // One package name starts with the other one.
        app.permissions.remove(APP)
        assertEquals(listOf(OTHER_APP), app.permissions.apps().map { it["package"] })
        assertEquals(State.NONE, app.permissions.check(plan, LOGIN))
        assertEquals(State.ALLOWED, app.permissions.check(other, LOGIN))
    }

    @Test
    fun permissionsSurviveTheProcess() {
        app.permissions.allow(plan, LOGIN)
        val key = app.permissions.arguments(plan).permission()["key"] as ByteArray
        val next = AppPermissions(app)
        assertEquals(State.ALLOWED, next.check(plan, LOGIN))
        assertTrue(key.contentEquals(next.arguments(plan).permission()["key"] as ByteArray))
        assertEquals(32, key.size)
        assertNotEquals(0, key.count { it != 0.toByte() })
    }

    private fun Map<String, Any?>.permission() = get("permission") as Map<*, *>

    @Test
    fun theWindowShowsTheNameOnOneLineAboveThePackage() {
        install(APP, "My Bank\ncom.example.bank\u202E", "first")
        val shown = texts(tap(suggest(), login).get()).map { it.text.toString() }
        assertEquals(shown.lastIndexOf(APP) - 1, shown.indexOf("My Bank com.example.bank"))
    }

    @Test
    fun namesAreShortAndWithoutControlCharacters() {
        assertEquals("Reader", appLabel(" Reader\t"))
        assertEquals("a b c", appLabel("a\u2028b\u0000\r\n c"))
        assertEquals("abcd", appLabel("a\u202Eb\u200Bc\u2066d"))
        assertNull(appLabel("\u200B \n"))
        assertEquals("a".repeat(39) + "…", appLabel("a".repeat(41)))
        assertEquals("😀".repeat(39) + "…", appLabel("😀".repeat(50)))
    }
}
