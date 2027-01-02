package design.codeux.authpass

import android.app.KeyguardManager
import android.app.assist.AssistStructure
import android.content.ComponentName
import android.content.IntentSender
import android.os.Bundle
import android.os.CancellationSignal
import android.service.autofill.FillCallback
import android.service.autofill.FillContext
import android.service.autofill.FillRequest
import android.service.autofill.FillResponse
import android.service.autofill.SaveCallback
import android.service.autofill.SaveInfo
import android.service.autofill.SaveRequest
import android.text.InputType
import android.util.Pair as AndroidPair
import android.view.View
import android.view.ViewStructure
import android.view.autofill.AutofillId
import android.view.autofill.AutofillValue
import design.codeux.autofill_service.WebDomain
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.mockito.ArgumentCaptor
import org.mockito.Mockito.`when`
import org.mockito.Mockito.any
import org.mockito.Mockito.mock
import org.mockito.Mockito.never
import org.mockito.Mockito.verify
import org.mockito.Mockito.verifyNoMoreInteractions
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowLog
import org.robolectric.util.ReflectionHelpers

private const val APP = "app.fixture"
private const val CHROME = "com.android.chrome"
private const val SITE = "login.example.com"
private const val BULLET = "\u2022"

/** Which forms can be saved, what Android gets to know about them, and what is
 * read from them. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [31, 34], application = PopupApplication::class, shadows = [TrustedChrome::class])
class SavePlanTest : PopupWindow() {
    private class Field(val node: AssistStructure.ViewNode) {
        val id: AutofillId get() = node.autofillId!!
    }

    @Before
    fun offerSave() = offerSave(true)

    private fun offerSave(on: Boolean) {
        app.getSharedPreferences("vault_timeouts", 0).edit().putBoolean("offerSave", on).commit()
    }

    private fun node(tag: String?, attributes: Map<String, String>) =
        mock(AssistStructure.ViewNode::class.java).also { node ->
            if (tag == null) return@also
            val html = mock(ViewStructure.HtmlInfo::class.java)
            `when`(html.tag).thenReturn(tag)
            `when`(html.attributes).thenReturn(attributes.map { AndroidPair(it.key, it.value) })
            `when`(node.htmlInfo).thenReturn(html)
        }

    private fun field(
        hint: String? = null,
        secret: Boolean = false,
        value: String? = null,
        tag: String? = null,
        attributes: Map<String, String> = emptyMap(),
        visible: Boolean = true,
    ): Field {
        val id = View(app).autofillId
        val type = InputType.TYPE_CLASS_TEXT or if (secret) InputType.TYPE_TEXT_VARIATION_PASSWORD else 0
        val node = node(tag, attributes)
        `when`(node.autofillId).thenReturn(id)
        `when`(node.autofillType).thenReturn(View.AUTOFILL_TYPE_TEXT)
        `when`(node.visibility).thenReturn(if (visible) View.VISIBLE else View.GONE)
        `when`(node.isEnabled).thenReturn(true)
        `when`(node.autofillHints).thenReturn(hint?.let { arrayOf(it) })
        `when`(node.inputType).thenReturn(type)
        `when`(node.autofillValue).thenReturn(value?.let { AutofillValue.forText(it) })
        return Field(node)
    }

    private fun input(
        type: String,
        autocomplete: String = "",
        name: String = "",
        value: String? = null,
        prediction: String = "",
        visible: Boolean = true,
        label: String = "",
    ) = field(
        secret = type == "password", value = value, tag = "input", visible = visible,
        attributes = mapOf("type" to type, "autocomplete" to autocomplete, "name" to name,
            "computed-autofill-hints" to prediction, "label" to label),
    )

    private fun username(value: String? = null) = field("username", value = value)
    private fun password(value: String? = null) = field("password", secret = true, value = value)
    private fun newPassword(value: String? = null) = field("newPassword", secret = true, value = value)

    private fun parent(node: AssistStructure.ViewNode, children: List<AssistStructure.ViewNode>) = node.also {
        `when`(node.childCount).thenReturn(children.size)
        children.forEachIndexed { index, child -> `when`(node.getChildAt(index)).thenReturn(child) }
    }

    private fun screen(requester: String, vararg nodes: AssistStructure.ViewNode): AssistStructure {
        val root = parent(mock(AssistStructure.ViewNode::class.java), nodes.toList())
        val window = mock(AssistStructure.WindowNode::class.java)
        `when`(window.rootViewNode).thenReturn(root)
        val structure = mock(AssistStructure::class.java)
        `when`(structure.activityComponent).thenReturn(ComponentName(requester, "$requester.Login"))
        `when`(structure.windowNodeCount).thenReturn(1)
        `when`(structure.getWindowNodeAt(0)).thenReturn(window)
        return structure
    }

    private fun appForm(vararg fields: Field) = screen(APP, *fields.map { it.node }.toTypedArray())

    private fun page(vararg fields: Field, form: String = "form", scheme: String = "https"): AssistStructure.ViewNode {
        val body = parent(node("form", mapOf("name" to form)), fields.map { it.node })
        return parent(node("html", emptyMap()), listOf(body)).also {
            `when`(it.webDomain).thenReturn(SITE)
            `when`(it.webScheme).thenReturn(scheme)
        }
    }

    /** A page of Chrome with several forms, each with a name. */
    private fun webForms(vararg forms: Pair<String, List<Field>>): AssistStructure {
        val nodes = forms.map { (name, fields) ->
            parent(node("form", mapOf("name" to name)), fields.map { it.node })
        }
        return screen(CHROME, parent(node("html", emptyMap()), nodes).also {
            `when`(it.webDomain).thenReturn(SITE)
            `when`(it.webScheme).thenReturn("https")
        })
    }

    private fun webForm(vararg fields: Field, form: String = "form") = screen(CHROME, page(*fields, form = form))

    private fun plan(structure: AssistStructure) = app.popupForm(structure)?.savePlan()

    private fun assertRefused(structure: AssistStructure) = assertNull(plan(structure))

    // Forms

    @Test
    fun aLoginHasTheSameFieldsAsForFilling() {
        val username = username()
        val password = password()
        val form = appForm(username, password)
        val fill = app.popupPlan(form)!!
        assertEquals(SavePlan(fill.activity, null, username.id, password.id, null), plan(form))
        assertEquals(username.id, fill.username)
        assertEquals(password.id, fill.password)
    }

    @Test
    fun aSignUpIsOnlyForSaving() {
        val username = username()
        val first = newPassword()
        val second = newPassword()
        for (form in listOf(appForm(username, first), appForm(username, first, second), appForm(first))) {
            assertNull(app.popupPlan(form))
            assertEquals(first.id, plan(form)!!.password)
        }
        assertNull(plan(appForm(username, first))!!.repeated)
        assertEquals(second.id, plan(appForm(username, first, second))!!.repeated)
        assertNull(plan(appForm(first))!!.username)
        val newUsername = field("newUsername")
        assertEquals(newUsername.id, plan(appForm(newUsername, first))!!.username)
    }

    @Test
    fun aWebsiteCanHaveASignUp() {
        val username = input("text", "username")
        val first = input("password", "new-password")
        val second = input("password", "new-password", "password_confirmation")
        val form = webForm(input("email", "email"), username, first, second, form = "signup")
        assertNull(app.popupPlan(form))
        val plan = plan(form)!!
        assertEquals(SITE, plan.site!!.domain)
        assertEquals(listOf(username.id, first.id, second.id), listOf(plan.username, plan.password, plan.repeated))
    }

    @Test
    fun refusesFormsForSomethingElse() {
        val new = newPassword()
        assertRefused(appForm(username()))
        assertRefused(appForm(username(), password(), new))
        assertRefused(appForm(username(), new, newPassword(), newPassword()))
        assertRefused(appForm(username(), username(), new))
        assertRefused(appForm(username(), new, field(secret = true)))
        assertRefused(appForm(new, field("smsOTPCode")))
        assertRefused(appForm(new, field("creditCardNumber")))
        // Not a password.
        assertRefused(appForm(username(), field("newPassword")))
        assertRefused(appForm(username(), new, field("newPassword")))
    }

    @Test
    fun refusesWebFormsForSomethingElse() {
        val username = input("text", "username")
        val new = input("password", "new-password")
        assertNotNull(plan(webForm(username, new)))
        assertRefused(webForm(username, new, input("password", "current-password")))
        assertRefused(webForm(username, new, input("password", "current-password", visible = false)))
        assertRefused(webForm(username, new, input("password")))
        assertRefused(webForm(username, new, input("text", "one-time-code")))
        assertRefused(webForm(username, new, input("text", "cc-number")))
        assertRefused(webForm(username, new, input("text", name = "otp")))
        assertRefused(webForm(username, new, input("text", prediction = "CREDIT_CARD_NUMBER")))
        assertRefused(webForm(username, new, input("password", name = "current_password", visible = false)))
        for (name in listOf("confirmation_code", "verificationCode", "sms-code", "code", "TAN", "cvv")) {
            assertRefused(webForm(username, new, input("text", name = name)))
        }
        for (form in listOf("change-password", "resetPassword", "forgotPasswordForm", "update-password",
            "set_password", "edit_password", "recover")) {
            assertRefused(webForm(username, new, form = form))
        }
    }

    @Test
    fun aSignUpCanHaveOtherFields() {
        val new = input("password", "new-password", "password")
        for (name in listOf("postal_code", "country_code", "promo code", "verify_email", "settings")) {
            assertNotNull(name, plan(webForm(new, input("text", name = name), form = "new_user")))
        }
        assertNotNull(plan(webForm(new, input("password", "new-password", "verify_password"))))
    }

    @Test
    fun aCodeOrCardIsNoLogin() {
        for (name in listOf("cvv", "cvc", "tan", "securitycode", "smscode", "passcode")) {
            val form = webForm(input("text", name = "cardnumber"), input("password", name = name))
            assertRefused(form)
            assertRefused(webForm(input("password", "current-password", name)))
        }
        assertNotNull(plan(webForm(input("text", name = "login"), input("password", name = "pin"))))
        // The code has a field of its own here.
        assertNotNull(plan(webForm(input("text", "username"), input("password", "current-password", "password"),
            input("text", "one-time-code"))))
    }

    @Test
    fun aLoginNeverPairsFieldsFromDifferentForms() {
        val user = input("text", "username", value = "someone")
        val password = input("password", "current-password", value = "synthetic")
        val separate = webForms("find" to listOf(user), "login" to listOf(password))
        assertNull(app.popupPlan(separate)!!.username)
        assertTyped(read(separate), null, "synthetic")
        verify(user.node, never()).autofillValue
        val together = webForms("find" to emptyList(), "login" to listOf(user, password))
        assertEquals(user.id, app.popupPlan(together)!!.username)
        assertTyped(read(together), "someone", "synthetic")
    }

    /** As Chromium reports a form in a frame: the page around it has the form, and
     * each field its own address. */
    private fun embedded(
        vararg fields: Pair<String, Field>, top: String = "www.example.com", scheme: String = "https",
    ): AssistStructure {
        fields.forEach { (site, field) ->
            `when`(field.node.webDomain).thenReturn(site)
            `when`(field.node.webScheme).thenReturn(scheme)
        }
        val form = parent(node("form", mapOf("name" to "")), fields.map { it.second.node })
        `when`(form.webDomain).thenReturn(top)
        `when`(form.webScheme).thenReturn("https")
        return screen(CHROME, form)
    }

    // AutoFill rule: embedded-forms
    @Test
    fun fillsAnEmbeddedFormOfTheSameWebsiteButDoesNotSaveIt() {
        // App Store Connect marks neither field as a password.
        val username = input("text", "username webauthn", "account_name_text_field")
        val password = input("password", "off", "password_text_field", label = "Password")
        val form = embedded(SITE to username, SITE to password)
        val plan = app.popupPlan(form)!!
        assertEquals(WebDomain("https", SITE), plan.site)
        assertEquals(WebDomain("https", "www.example.com"), plan.page)
        assertEquals(listOf(username.id, password.id), plan.fields)
        assertEquals(mapOf("scheme" to "https", "domain" to "www.example.com"), plan.arguments(1)["page"])
        // Only the address of the form counts, not that of the page around it.
        assertTrue(plan.isSavedIn(listOf("https://$SITE")))
        assertFalse(plan.isSavedIn(listOf("https://www.example.com")))
        assertRefused(form)
        assertRefused(embedded(SITE to input("text", "username"), SITE to input("password", "new-password")))
        assertNull(app.popupPlan(webForm(username, password))!!.page)

        val code = input("text", "one-time-code")
        assertEquals("www.example.com", app.popupPlan(embedded(SITE to code))!!.page!!.domain)
        val first = input("text", "username", "username")
        assertEquals("www.example.com", app.popupPlan(embedded(SITE to first))!!.page!!.domain)
    }

    // AutoFill rule: embedded-forms
    @Test
    fun refusesOtherEmbeddedForms() {
        fun user() = input("text", "username")
        fun secret() = input("password", "current-password")
        val other = "login.other.example"
        assertNotNull(app.popupPlan(embedded(SITE to user(), SITE to secret())))
        // Another website, also if only one field or a field for something else is from there.
        assertNull(app.popupPlan(embedded(other to user(), other to secret())))
        assertNull(app.popupPlan(embedded(other to user(), SITE to secret())))
        assertNull(app.popupPlan(embedded(SITE to user(), SITE to secret(), other to input("text"))))
        // Two addresses of the same website for one login.
        assertNull(app.popupPlan(embedded("www.example.com" to user(), SITE to secret())))
        assertNull(app.popupPlan(embedded("help.example.com" to user(), SITE to secret())))
        // The login of the page itself, next to a frame.
        assertNull(app.popupPlan(embedded(SITE to user(), SITE to secret(), "a.example.com" to input("text"), top = SITE)))
        assertNull(app.popupPlan(embedded(SITE to user(), SITE to secret(), scheme = "http")))
    }

    // AutoFill rule: embedded-forms
    @Test
    fun offersNothingIfDartSaysItIsAnotherWebsite() {
        val form = embedded(
            "a.github.io" to input("text", "username"), "a.github.io" to input("password", "current-password"),
            top = "b.github.io",
        )
        val offered = answer(form) { flutter.answer("matches", texts + ("id" to sequence())) }
        assertEquals(1, offered!!.rows)
        assertNull(offered.save)
        flutter.calls.clear()
        assertNull(answer(form) { flutter.answer("matches", mapOf("refused" to true)) })
    }

    /** Some websites call their password that. */
    @Test
    fun fillsAPasscodeButDoesNotSaveIt() {
        for (name in listOf("passcode", "passcode1", "onlinePasscode", "user_passcode")) {
            for (field in listOf(input("password", "current-password", name), input("password", name = name))) {
                val form = webForm(input("text", "username"), field)
                assertEquals(field.id, app.popupPlan(form)?.password)
                assertRefused(form)
            }
        }
        assertNull(app.popupPlan(webForm(input("text", "username"), input("password", "current-password", "onetimepasscode"))))
        assertRefused(webForm(input("email", "email"), input("password", "new-password", "passcode")))
    }

    @Test
    fun maskedCodesAreNotPasswordsInAndroidOrTheBrowserExtension() {
        // AutoFill rule: password-fields. Shared with check_fields.mjs.
        val names = requireNotNull(javaClass.getResourceAsStream("/autofill-password-fields.txt"))
            .bufferedReader().use { it.readLines() }
        check(names.isNotEmpty())
        for (name in names) {
            for (hint in listOf("", "password", "current-password", "one-time-code")) {
                val form = webForm(input("password", hint, name))
                assertNull("$name $hint", app.popupPlan(form))
                assertRefused(form)
            }
        }
    }

    @Test
    fun aPasscodeNextToACardNumberHasToBeALogin() {
        fun offers(vararg fields: Field) = app.popupPlan(webForm(*fields)) != null
        val passcode = input("password", name = "passcode")
        assertFalse(offers(input("text", name = "cardnumber"), passcode))
        assertFalse(offers(input("text", name = "cvv"), passcode))
        assertTrue(offers(input("text", "username", "cardnumber"), passcode))
        assertTrue(offers(input("text", name = "cardnumber"), input("password", "current-password", "passcode")))
        assertTrue(offers(input("text", name = "customer"), passcode))
    }

    /** Firefox passes the attributes of the page on. Its hints are its own: always
     * "password" for a masked field, and a guess for the username before it. */
    private fun firefoxInput(type: String, hint: String?, name: String, autocomplete: String? = null) = field(
        hint, secret = type == "password", tag = "input",
        attributes = mapOf("type" to type, "name" to name) + autocomplete?.let { mapOf("autocomplete" to it) }.orEmpty(),
    )

    @Test
    fun aGuessOfTheBrowserMakesNoLoginOfACard() {
        fun offers(vararg fields: Field) = app.popupPlan(webForm(*fields)) != null
        val passcode = firefoxInput("password", "password", "passcode")
        for (hint in listOf(null, "username")) {
            assertFalse("$hint", offers(firefoxInput("text", hint, "cardnumber"), passcode))
            assertFalse("$hint", offers(firefoxInput("text", hint, "number", "cc-number"), passcode))
        }
        assertFalse(offers(firefoxInput("email", null, "email"), firefoxInput("text", null, "cvv"), passcode))
        assertFalse(offers(input("text", name = "number", prediction = "CREDIT_CARD_NUMBER"), passcode))
        assertTrue(offers(firefoxInput("text", "username", "cardnumber", "username"), passcode))
        assertTrue(offers(firefoxInput("text", "username", "cardnumber"),
            firefoxInput("password", "password", "passcode", "current-password")))
        assertTrue(offers(firefoxInput("text", "username", "customer"), passcode))
        // Chrome only has the hints of the page.
        assertTrue(offers(field("username", tag = "input", attributes = mapOf("type" to "text",
            "name" to "cardnumber", "computed-autofill-hints" to "")), passcode))
        // The other form is a payment.
        val login = listOf(firefoxInput("text", "username", "customer"), passcode)
        assertNotNull(app.popupPlan(webForms("login" to login, "pay" to listOf(firefoxInput("text", null, "cardnumber")))))
        assertNull(app.popupPlan(webForms("search" to listOf(firefoxInput("text", null, "q", "username")),
            "pay" to listOf(firefoxInput("text", null, "cardnumber"), passcode))))
    }

    @Test
    fun wordsForACodeCanBeAnywhereInAPasscodeField() {
        fun offers(hint: String?, vararg texts: Pair<String, String>) = app.popupPlan(webForm(field(
            hint, secret = true, tag = "input", attributes = mapOf("type" to "password") + texts,
        ))) != null
        for (hint in listOf("password", "current-password")) {
            for (text in listOf("placeholder" to "Sent via SMS", "placeholder" to "From your email", "id" to "sms-field",
                "label" to "SMS passcode", "label" to "Enter the code we sent by SMS", "label" to "Email passcode",
                "label" to "Verification")) {
                assertFalse("$hint $text", offers(hint, "name" to "passcode", text))
            }
            assertFalse(offers(hint, "name" to "field1", "label" to "SMS passcode"))
            // Chrome takes the text around a field if it has no label.
            for (text in listOf("placeholder" to "Your passcode", "label" to "Passcode", "label" to "Email address",
                "label" to "Security", "id" to "login")) {
                assertTrue("$hint $text", offers(hint, "name" to "passcode", text))
            }
            assertTrue(offers(hint, "name" to "password", "label" to "Sign in with SMS"))
        }
    }

    @Test
    fun anUnrelatedFormCannotAuthorizeAFormlessCardPasscode() {
        val card = firefoxInput("text", null, "cardnumber", "cc-number")
        val passcode = firefoxInput("password", "password", "passcode")
        val login = parent(node("form", mapOf("name" to "login")),
            listOf(firefoxInput("text", "username", "user", "username").node))
        fun pageWith(vararg children: AssistStructure.ViewNode) = screen(CHROME,
            parent(node("html", emptyMap()), children.toList()).also {
                `when`(it.webDomain).thenReturn(SITE)
                `when`(it.webScheme).thenReturn("https")
            })
        assertNull(app.popupPlan(pageWith(card.node, passcode.node)))
        val withLogin = pageWith(login, card.node, passcode.node)
        assertRefused(withLogin)
        assertNull(app.popupPlan(withLogin))
    }

    @Test
    fun aSeparatePaymentDoesNotBlockAFormlessLogin() {
        val user = firefoxInput("text", "username", "customer")
        val passcode = firefoxInput("password", "password", "passcode")
        val payment = parent(node("form", mapOf("name" to "payment")),
            listOf(firefoxInput("text", null, "cardnumber", "cc-number").node))
        val page = screen(CHROME,
            parent(node("html", emptyMap()), listOf(payment, user.node, passcode.node)).also {
                `when`(it.webDomain).thenReturn(SITE)
                `when`(it.webScheme).thenReturn("https")
            })
        assertEquals(passcode.id, app.popupPlan(page)?.password)
    }

    @Test
    fun aCardFieldCannotDoubleAsALogin() {
        val form = webForm(input("password", "current-password cc-csc"))
        assertNull(app.popupPlan(form))
        assertRefused(form)
        val code = webForm(input("password", "current-password", "cvv"),
            input("password", visible = false))
        assertNull(app.popupPlan(code))
        assertRefused(code)
        assertNull(app.popupPlan(webForm(input("password", "current-password", prediction = "ONE_TIME_CODE"))))
        assertNotNull(plan(webForm(input("password", "current-password"),
            input("password", name = "cvv", visible = false))))
    }

    // Codes. AutoFill rule: code-fields (docs/autofill/rules.md)

    private fun codeOf(structure: AssistStructure) = app.popupPlan(structure)?.code

    @Test
    fun aMarkedCodeFieldGetsOnlyACode() {
        for (field in listOf(
            input("text", "one-time-code"), input("tel", "section-login one-time-code"),
            input("number", name = "otp"), input("text", "off", "totpPin"), input("text", name = "verification_code"),
            input("text", name = "user[otp_attempt]"), input("text", name = "twoFactorCode"),
            input("text", "one-time-code", label = "Country code (CC)"),
            input("tel", "one-time-code", label = "Cc"),
        )) {
            val form = webForm(field)
            assertEquals(PopupPlan(ComponentName(CHROME, "$CHROME.Login"), WebDomain("https", SITE), null, null, field.id),
                app.popupPlan(form))
            assertRefused(form)
        }
        for (hint in listOf("2faAppOTPCode", "smsOTPCode")) {
            val field = field(hint)
            assertEquals(field.id, codeOf(appForm(field)))
        }
        for (name in listOf("otp_input", "acc_verification_code", "ACCVerificationCode", "ACCverificationCode",
            "ACCsecurityCode", "UCCverificationCode", "successVerificationCode")) {
            val named = field().also { `when`(it.node.idEntry).thenReturn(name) }
            assertEquals(named.id, codeOf(appForm(named)))
        }
    }

    @Test
    fun aCardLabelVetoesACodeButALabelAloneNeverRequestsOne() {
        for (field in listOf(
            input("text", name = "securityCode", label = "Card security code"),
            input("text", "one-time-code", label = "Use your credit card"),
            input("text", "one-time-code", label = "CC security code"),
            input("text", "one-time-code", name = "cc"),
            input("tel", "one-time-code", label = "CVC"),
            input("text", name = "verificationCode", label = "Card verification number"),
            input("text", label = "Verification code"),
        )) {
            assertNull(app.popupPlan(webForm(field)))
        }
        val code = input("text", name = "securityCode", label = "Security code")
        assertEquals(code.id, codeOf(webForm(code)))
    }

    @Test
    fun aCodeIsNeverGuessed() {
        fun short(name: String) = input("tel", name = name).also { `when`(it.node.maxTextLength).thenReturn(6) }
        for (field in listOf(
            short("field"), short("code"), short("pin"), short("postalcode"), short("coupon_code"),
            // A guess of the browser, or something else that the page says.
            input("text", name = "field", prediction = "ONE_TIME_CODE"),
            input("text", "username", "otp"), input("text", "cc-csc", "security_code"),
            input("text", name = "cvv_security_code"), input("text", name = "cardSecurityCode"),
            input("text", name = "card_verification_code"), input("text", name = "cvv2_verification_code"),
            // Some websites mark a password like this to keep password managers out.
            input("password", "one-time-code"), input("text", "one-time-code", visible = false),
        )) {
            assertNull(app.popupPlan(webForm(field)))
        }
        for (name in listOf("cvv_security_code", "cvc2VerificationCode", "card_number_security_code",
            "CVVSecurityCode", "cvvsecuritycode", "ccv_security_code", "cvn_verification_code", "cc_security_code",
            "CVCVerificationCode", "CVNSecurityCode", "CCVSecurityCode", "CSCSecurityCode", "CCVerificationCode",
            "CVVsecurityCode", "CVVverificationCode", "CCsecurityCode", "CCverificationCode",
            "CVCsecurityCode", "CVCverificationCode", "CSCsecurityCode", "CVNverificationCode",
            "cvcsecuritycode", "ccvsecuritycode", "CCVsecurityCode", "billingCCsecurityCode",
            "cardCCverificationCode", "CC2SecurityCode", "CC2securityCode", "CVC2securityCode")) {
            val card = field().also { `when`(it.node.idEntry).thenReturn(name) }
            assertNull(name, app.popupPlan(appForm(card)))
        }
        assertNull(app.popupPlan(appForm(field("smsOTPCode1"))))
        assertNull(app.popupPlan(appForm(field("one-time-code", secret = true))))
        val pin = field("2faAppOTPCode").also {
            `when`(it.node.inputType).thenReturn(InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_VARIATION_PASSWORD)
        }
        assertNull(app.popupPlan(appForm(pin)))
    }

    @Test
    fun aCodeNeverGetsIntoOneOfSeveralBoxes() {
        fun box(length: Int, enabled: Boolean = true) = input("text", "one-time-code").also {
            `when`(it.node.maxTextLength).thenReturn(length)
            `when`(it.node.isEnabled).thenReturn(enabled)
        }
        fun plain() = input("text")
        assertNull(app.popupPlan(webForm(box(1))))
        assertNull(app.popupPlan(webForm(box(4))))
        assertNotNull(app.popupPlan(webForm(box(6))))
        // Only the first one is marked, and the page can enable the others later.
        assertNull(app.popupPlan(webForm(input("text", "one-time-code"), plain(), plain())))
        assertNull(app.popupPlan(webForm(input("text", "one-time-code"), box(1, enabled = false))))
        assertNull(app.popupPlan(webForm(input("text", "one-time-code"), input("text", "one-time-code"))))
        assertNull(app.popupPlan(appForm(field("smsOTPCode"), field())))
        // A search in another form isn't part of it, and neither is the address bar.
        val code = input("text", "one-time-code")
        assertEquals(code.id, codeOf(webForms("search" to listOf(plain()), "code" to listOf(code))))
        assertEquals(code.id, codeOf(screen(CHROME, field().node, page(code))))
    }

    @Test
    fun aCodeNeedsAWebsiteSomebodyCanVouchFor() {
        val code = input("text", "one-time-code")
        assertNull(app.popupPlan(screen(CHROME, page(code, scheme = "http"))))
        assertNull(app.popupPlan(screen(APP, page(code))))
        assertNull(app.popupPlan(screen("other.browser", page(code))))
        assertNull(app.popupPlan(screen(CHROME, field("smsOTPCode").node)))
        assertNull(app.popupPlan(screen(CHROME, page(input("text")), field("smsOTPCode").node)))
    }

    @Test
    fun theFieldDecidesBetweenALoginAndACode() {
        val username = input("text", "username")
        val password = input("password", "current-password")
        val code = input("text", "one-time-code")
        val form = webForms("login" to listOf(username, password), "code" to listOf(code))
        val login = PopupPlan(ComponentName(CHROME, "$CHROME.Login"), WebDomain("https", SITE), username.id, password.id)
        assertEquals(login, app.popupPlan(form))
        assertEquals(login, app.popupPlan(form, password.id))
        assertEquals(code.id, app.popupPlan(form, code.id)!!.code)
        assertEquals(listOf(login, app.popupPlan(form, code.id)), app.popupPlans(form))
        // Saving only looks at the login.
        assertEquals(password.id, plan(form)!!.password)
    }

    @Test
    fun takesTheUsernameOfTheSameForm() {
        val search = input("text", name = "username")
        val new = input("password", "new-password")
        val plan = plan(webForms("find" to listOf(search), "signup" to listOf(input("email", "email"), new)))!!
        assertEquals(new.id, plan.password)
        assertNull(plan.username)
        val username = input("text", name = "username")
        assertEquals(username.id,
            plan(webForms("find" to listOf(search), "signup" to listOf(username, new)))!!.username)
        // Not a password and its repetition.
        assertRefused(webForms("one" to listOf(new), "two" to listOf(input("password", "new-password"))))
    }

    @Test
    fun refusesWebsitesNobodyCanVouchFor() {
        val username = input("text", "username")
        val new = input("password", "new-password")
        assertRefused(screen(CHROME, page(username, new, scheme = "http")))
        assertRefused(screen(APP, page(username, new)))
        assertRefused(screen("other.browser", page(username, new)))
        // The dialog of a browser itself, next to the page or alone.
        assertRefused(screen(CHROME, username().node, newPassword().node))
        assertRefused(screen(CHROME, page(username, new), newPassword().node))
        assertRefused(screen(CHROME, page(new), field("newUsername").node))
        assertRefused(screen(CHROME, username().node, password().node))
    }

    // Chrome's HTTP authentication prompt has native fields. Both get the
    // challenger's URL. Android may add a passwordAuto hint.
    private fun httpField(secret: Boolean, domain: String? = SITE, scheme: String = "https"): Field {
        val field = field(secret = secret)
        val node = field.node
        `when`(node.className).thenReturn("android.widget.EditText")
        `when`(node.idPackage).thenReturn(CHROME)
        `when`(node.idEntry).thenReturn(if (secret) "password" else "username")
        `when`(node.webDomain).thenReturn(domain)
        `when`(node.webScheme).thenReturn(scheme)
        if (!secret) {
            `when`(node.inputType).thenReturn(InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS)
        }
        return field
    }

    private fun withDialog(background: AssistStructure, dialog: AssistStructure): AssistStructure {
        val window = dialog.getWindowNodeAt(0)
        `when`(background.windowNodeCount).thenReturn(2)
        `when`(background.getWindowNodeAt(1)).thenReturn(window)
        return background
    }

    @Test
    fun fillsBothFieldsInChromeHttpAuthentication() {
        val user = httpField(false)
        val password = httpField(true)
        val dialog = screen(CHROME, user.node, password.node)
        assertNotNull(app.popupPlan(dialog))
        `when`(password.node.autofillHints).thenReturn(arrayOf("passwordAuto"))
        val prompt = withDialog(screen(CHROME), dialog)
        val login = requireNotNull(app.popupPlan(prompt))
        assertEquals(user.id, login.username)
        assertEquals(password.id, login.password)
        assertTrue(login.isSavedIn(listOf("https://$SITE")))
        assertFalse(login.isSavedIn(listOf("https://other.example.com")))
        assertRefused(prompt) // Filling only. No new save prompt.
        verify(user.node, never()).autofillValue
        verify(password.node, never()).autofillValue
        eachAnswer({ response, rows ->
            assertEquals(rows, response!!.rows)
            assertNull(response.save)
        }, prompt)
        // A regular full-screen unlock stops Chrome and dismisses the prompt.
        val picker = shadowOf(tap(requireNotNull(app.unlock).token, prompt).get()).nextStartedActivity
        assertEquals(HttpAuthUnlockActivity::class.java.name, picker.component?.className)
    }

    @Test
    fun requiresTwoNativeFieldsWithTheSameTrustedHttpsSite() {
        val user = httpField(false).node
        val password = httpField(true).node
        fun refused(vararg nodes: AssistStructure.ViewNode) {
            assertNull(app.popupPlan(screen(CHROME, *nodes)))
        }
        assertNull(app.popupPlan(screen(APP, user, password)))
        assertNull(app.popupPlan(screen("other.browser", user, password)))
        assertNull(app.popupPlan(withDialog(screen(CHROME, user), screen(CHROME, password))))
        val dialog = screen(CHROME, user, password)
        assertNull(app.popupPlan(withDialog(screen(CHROME, page()), dialog)))
        assertNull(app.popupPlan(withDialog(screen(CHROME, field().node), dialog)))
        val extraWindow = withDialog(screen(CHROME), dialog)
        `when`(extraWindow.windowNodeCount).thenReturn(3)
        assertNull(app.popupPlan(extraWindow))
        refused(httpField(false).node.also {
            `when`(it.idEntry).thenReturn("query")
        }, password)
        refused(user, httpField(true).node.also {
            `when`(it.idPackage).thenReturn(APP)
        })
        refused(user, httpField(true, "other.example.com").node)
        refused(httpField(false, null).node, password)
        refused(user, httpField(true, null).node)
        refused(httpField(false, scheme = "http").node, httpField(true, scheme = "http").node)
        refused(parent(node(null, emptyMap()), listOf(httpField(false, null).node, password)).also {
            `when`(it.webDomain).thenReturn(SITE)
            `when`(it.webScheme).thenReturn("https")
        })
        refused(user, password, page())
        refused(password, user)
        refused(password)
        refused(user, password, field().node)
        refused(user, password, field(visible = false).node)
        refused(user, password, field("smsOTPCode").node)
        refused(httpField(false).node.also {
            `when`(it.inputType).thenReturn(InputType.TYPE_CLASS_TEXT)
        }, password)
        refused(httpField(false).node.also {
            `when`(it.autofillHints).thenReturn(arrayOf("smsOTPCode"))
        }, password)
        val sameId = user.autofillId
        refused(user, httpField(true).node.also {
            `when`(it.autofillId).thenReturn(sameId)
        })
        `when`(password.isEnabled).thenReturn(false)
        refused(user, password)
        `when`(password.isEnabled).thenReturn(true)
        `when`(password.autofillHints).thenReturn(arrayOf("creditCardSecurityCode"))
        refused(user, password)
    }

    // Answers

    // Before the lines with `when`, because Mockito can't create a mock inside of one.
    private fun contexts(structures: List<AssistStructure>) = structures.map { structure ->
        mock(FillContext::class.java).also {
            `when`(it.structure).thenReturn(structure)
            `when`(it.requestId).thenReturn(System.identityHashCode(structure))
        }
    }

    /** With the forms of this session before it, and the state of the last answer. */
    private fun answer(
        structure: AssistStructure,
        flags: Int = 0,
        earlier: List<AssistStructure> = emptyList(),
        state: Bundle? = null,
        flutter: () -> Unit = {},
    ): FillResponse? {
        val contexts = contexts(earlier + structure)
        val request = mock(FillRequest::class.java)
        `when`(request.fillContexts).thenReturn(contexts)
        `when`(request.flags).thenReturn(flags)
        `when`(request.clientState).thenReturn(state)
        val callback = mock(FillCallback::class.java)
        PopupService(app).onFillRequest(request, CancellationSignal(), callback)
        flutter()
        idle(2)
        val response = ArgumentCaptor.forClass(FillResponse::class.java)
        verify(callback).onSuccess(response.capture())
        return response.value
    }

    private fun <T> Any.hidden(getter: String): T? = ReflectionHelpers.callInstanceMethod<T>(this, getter)
    private val FillResponse.save get() = hidden<SaveInfo>("getSaveInfo")
    private val FillResponse.rows get() = hidden<List<*>>("getDatasets").orEmpty().size
    private val FillResponse.state get() = SaveState.of(hidden<Bundle>("getClientState"))

    private fun assertAsksToSave(response: FillResponse?, plan: SavePlan) {
        val info = response!!.save!!
        assertArrayEquals(arrayOf(plan.password), info.hidden<Array<AutofillId>>("getRequiredIds"))
        assertEquals(listOfNotNull(plan.username, plan.repeated),
            info.hidden<Array<AutofillId>>("getOptionalIds").orEmpty().toList())
        assertEquals(SaveState(plan.username, listOfNotNull(plan.password, plan.repeated)), response.state)
        assertEquals(if (plan.site == null) SaveInfo.FLAG_SAVE_ON_ALL_VIEWS_INVISIBLE else 0,
            info.hidden<Int>("getFlags"))
    }

    /** Each way to answer a login, with the number of rows. */
    private fun eachAnswer(check: (FillResponse?, Int) -> Unit, form: AssistStructure) {
        val matches = texts + mapOf("previews" to true)
        flutter.calls.clear()
        check(answer(form) { flutter.answer("matches", matches + ("id" to sequence())) }, 1)
        // Flutter doesn't answer, so there is only "Unlock AuthPass".
        flutter.calls.clear()
        check(answer(form), 1)
        app.finishUnlock(engine)
        check(answer(form), 1)
    }

    private fun sequence() = flutter.arguments("matches")["id"]!!

    @Test
    fun everyAnswerToALoginAsksToSave() {
        val form = appForm(username(), password())
        eachAnswer({ response, rows ->
            assertAsksToSave(response, plan(form)!!)
            assertEquals(rows, response!!.rows)
        }, form)
    }

    @Test
    fun anAnswerWithoutAnyRowAsksToSave() {
        val form = appForm(username(), password())
        // Something else ended the request, so there is not even "Unlock AuthPass".
        val ended = answer(form) { app.begin() }
        assertAsksToSave(ended, plan(form)!!)
        assertEquals(0, ended!!.rows)
        shadowOf(app.getSystemService(KeyguardManager::class.java)).setKeyguardLocked(true)
        app.finishUnlock(engine)
        val locked = answer(form)
        assertAsksToSave(locked, plan(form)!!)
        assertEquals(0, locked!!.rows)
        offerSave(false)
        assertNull(answer(form))
    }

    @Test
    fun aSignUpGetsAnAnswerWithoutRows() {
        for (form in listOf(
            appForm(newPassword()),
            appForm(username(), newPassword(), newPassword()),
            webForm(input("text", "username"), input("password", "new-password")),
        )) {
            val response = answer(form)
            assertAsksToSave(response, plan(form)!!)
            assertEquals(0, response!!.rows)
        }
    }

    @Test
    fun aLoginOnAWebsiteAsksToo() {
        val form = webForm(input("text", "username"), input("password", "current-password"))
        assertAsksToSave(answer(form), plan(form)!!)
    }

    @Test
    fun nothingChangesWithTheSwitchOff() {
        offerSave(false)
        val form = appForm(username(), password())
        eachAnswer({ response, rows ->
            assertNull(response!!.save)
            assertNull(response.hidden<Bundle>("getClientState"))
            assertEquals(rows, response.rows)
        }, form)
        assertNull(answer(appForm(username(), newPassword())))
        assertNull(answer(webForm(input("text", "username"), input("password", "new-password"))))
        val website = answer(webForm(input("text", "username"), input("password", "current-password")))!!
        assertEquals(1, website.rows)
        assertNull(website.save)
        val first = answer(appForm(username()), earlier = listOf(form), state = state(form).toBundle())!!
        assertNull(first.save)
        assertEquals(1, first.rows)
    }

    @Test
    fun aRefusedFormKeepsTheEarlierOne() {
        val first = newPassword()
        val form = appForm(username(), first)
        val state = state(form).toBundle()
        // The same form after a tap on the eye.
        val shown = appForm(username(), field("newPassword"), field("phone"))
        val response = answer(shown, earlier = listOf(form), state = state)
        assertAsksToSave(response, plan(form)!!)
        assertEquals(0, response!!.rows)
        // Several of them.
        assertAsksToSave(answer(appForm(field(secret = true)), earlier = listOf(form, shown),
            state = response.hidden<Bundle>("getClientState")), plan(form)!!)
        // A new form replaces it.
        val next = appForm(username(), password())
        assertAsksToSave(answer(next, earlier = listOf(form), state = state), plan(next)!!)
        // Without the state, or with that of another form.
        assertNull(answer(shown, earlier = listOf(form)))
        assertNull(answer(shown, earlier = listOf(form), state = state(next).toBundle()))
        assertNull(answer(shown, FillRequest.FLAG_COMPATIBILITY_MODE_REQUEST, listOf(form), state))
    }

    @Test
    fun theSwitchIsOffUntilSomebodyTurnsItOn() {
        app.getSharedPreferences("vault_timeouts", 0).edit().clear().commit()
        assertNull(answer(appForm(username(), newPassword())))
    }

    @Test
    fun neverAsksInTheCompatibilityMode() {
        val flags = FillRequest.FLAG_COMPATIBILITY_MODE_REQUEST or FillRequest.FLAG_MANUAL_REQUEST
        assertNull(answer(appForm(username(), password()), flags)!!.save)
        assertNull(answer(appForm(username(), newPassword()), flags))
        assertNotNull(answer(appForm(username(), newPassword()), FillRequest.FLAG_MANUAL_REQUEST))
    }

    @Test
    fun otherFormsStillGetNoAnswer() {
        assertNull(answer(appForm(field("emailAddress"))))
        assertNull(answer(appForm(field("emailOTPCode"))))
        // It can be filled, but never saved.
        assertNull(answer(appForm(field("smsOTPCode")))!!.save)
    }

    @Test
    fun aUsernameIsNotAnEmailSubscriptionOrARegistration() {
        val user = username()
        val native = appForm(user)
        assertNull(app.popupPlan(native)!!.password)
        assertEquals(user.id, app.popupPlan(native)!!.username)
        val first = answer(native)!!
        assertEquals(SaveInfo.FLAG_DELAY_SAVE, first.save!!.hidden<Int>("getFlags"))
        assertEquals(user.id, first.state.earlierUsername)
        verify(user.node, never()).autofillValue
        val website = webForm(input("email", "username"))
        assertNotNull(app.popupPlan(website))
        assertNotNull(app.popupPlan(webForm(input("email", name = "loginfmt"))))
        val google = webForm(input("text", "username webauthn"), input("password", visible = false),
            input("text", visible = false))
        assertNull(app.popupPlan(google)!!.password)
        assertNull(plan(google))
        for (form in listOf(
            webForm(input("email", "email")), webForm(input("email", "username"), form = "register"),
            webForm(input("email", "username", "otp")), webForm(input("email", "username"), input("text")),
            webForm(input("email", "username", prediction = "CREDIT_CARD_NUMBER")),
            webForm(input("email", "username"), input("password", "new-password", visible = false)),
            appForm(username(), field("phone")), appForm(field("newUsername")),
            screen(CHROME, page(input("text", "username"), scheme = "http")),
        )) assertNull(app.popupPlan(form))
    }

    @Test
    fun nativeAccountFieldRequiresTheAccountAction() {
        val email = field("emailAddress")
        `when`(email.node.idEntry).thenReturn("auto_complete_input_email")
        val action = node(null, emptyMap())
        `when`(action.idEntry).thenReturn("btn_add_google_account")
        assertNull(app.popupPlan(screen(APP, email.node, action)))
        `when`(action.isEnabled).thenReturn(true)
        assertEquals(email.id, app.popupPlan(screen(APP, email.node, action))!!.username)
        assertNull(app.popupPlan(screen(APP, email.node)))
    }

    @Test
    fun usesTheMostRecentFirstScreenOnlyWithinTheSameVerifiedAttempt() {
        val email = input("email", "username", value = "synthetic")
        val password = input("password", "current-password", value = "secret")
        val first = webForm(email)
        val last = webForm(password)
        answer(first)
        val saved = answer(last, earlier = listOf(first))!!.state
        assertNotNull(saved.attempt)
        assertTyped(read(listOf(first, last), saved), "synthetic", "secret")
        val otherField = appForm(field("smsOTPCode"))
        val keep = answer(otherField, earlier = listOf(first, last), state = saved.toBundle())!!.state
        assertTyped(read(listOf(first, last, otherField), keep), "synthetic", "secret")
        assertTyped(read(listOf(webForm(email), last), saved), null, "secret")
        assertTyped(read(listOf(first, webForm(password)), saved), null, "secret")
        assertTyped(read(listOf(last), saved), null, "secret")
        assertTyped(read(listOf(first, last), saved.copy(attempt = "wrong")), null, "secret")
        assertTyped(read(listOf(first, appForm(username("other")), last), saved), null, "secret")
        val other = webForm(input("email", "username", value = "other"))
        answer(other)
        assertTyped(read(listOf(first, last), saved), null, "secret")
        assertNull(answer(last, earlier = listOf(first))!!.state.attempt)
        val fresh = answer(last, earlier = listOf(other))!!.state
        assertTyped(read(listOf(first, other, last), fresh), "other", "secret")
        app.split.clear()
        assertTyped(read(listOf(other, last), fresh), null, "secret")
    }

    @Test
    fun neverTakesThePasswordAsTheEarlierUsername() {
        for (reuse in listOf(true, false)) {
            val email = input("email", "username", value = "secret")
            val password = input("password", "current-password", value = "secret")
            if (reuse) {
                val id = email.id
                `when`(password.node.autofillId).thenReturn(id)
            }
            val first = webForm(email)
            val last = webForm(password)
            answer(first)
            val state = answer(last, earlier = listOf(first))!!.state
            if (reuse) assertNull(state.attempt)
            assertTyped(read(listOf(first, last), state), null, "secret")
        }
    }

    @Test
    fun aLaterCodeCanReuseNeitherLoginField() {
        for (reusePassword in listOf(false, true)) {
            val email = input("email", "username", value = "synthetic")
            val password = input("password", "current-password", value = "secret")
            val first = webForm(email)
            val second = webForm(password)
            answer(first)
            val state = answer(second, earlier = listOf(first))!!.state
            assertNotNull(state.attempt)
            val code = input("text", "one-time-code")
            val id = if (reusePassword) password.id else email.id
            `when`(code.node.autofillId).thenReturn(id)
            val third = webForm(code)
            val saved = read(listOf(first, second, third), state)
            if (reusePassword) assertEquals(SaveProblem.UNCLEAR, saved)
            else assertTyped(saved, null, "secret")
            verify(code.node, never()).autofillValue
        }
    }

    @Test
    fun theSecondTapIsBoundToTheFirstChoiceAndExpires() {
        var now = 0L
        val split = SplitLogins(app) { now }
        val first = webForm(input("email", "username"))
        val last = webForm(input("password", "current-password"))
        val user = app.popupPlan(first)!!
        val password = app.popupPlan(last)!!
        val both = contexts(listOf(first, last))
        split.begin(user, both.take(1), false)
        assertNull(split.begin(password, both, false))
        split.filled(user, mapOf("login" to "entry", "account" to "account"))
        val independent = split.begin(password, both.takeLast(1), false)!!
        assertFalse(independent.linked)
        val next = split.begin(password, both, false)!!
        assertTrue(next.linked)
        assertFalse(split.valid(password, independent))
        assertTrue(split.valid(password, next))
        assertNull(split.earlier(password, both))
        assertFalse(split.valid(password.copy(site = null), next))
        // AutoFill rule: embedded-forms. The same form inside of another page.
        assertFalse(split.valid(password.copy(page = WebDomain("https", "www.example.com")), next))
        val code = app.popupPlan(webForm(input("text", "one-time-code")))!!
        assertEquals(false, code.arguments(1)["usernameOnly"])
        assertNull(split.begin(code, both, true))
        assertFalse(split.valid(password, next))
        split.begin(user, both.take(1), false)
        split.filled(user, mapOf("login" to "entry", "account" to "account"))
        val fresh = split.begin(password, both, false)!!
        now = 300_000
        assertFalse(split.valid(password, fresh))
        assertNull(split.begin(password, both, true))
    }

    // Requests to save

    private fun state(structure: AssistStructure) = plan(structure)!!.let {
        SaveState(it.username, listOfNotNull(it.password, it.repeated))
    }

    private fun read(structure: AssistStructure, state: SaveState = state(structure)) =
        read(listOf(structure), state)

    private fun read(structures: List<AssistStructure>, state: SaveState) =
        app.typedLogin(request(structures, state.toBundle()))

    private fun request(structures: List<AssistStructure>, state: Bundle?): SaveRequest {
        val contexts = contexts(structures)
        val request = mock(SaveRequest::class.java)
        `when`(request.fillContexts).thenReturn(contexts)
        `when`(request.clientState).thenReturn(state)
        return request
    }

    @Test
    fun readsTheFormThatAndroidAskedAbout() {
        val login = appForm(username("someone"), password("synthetic"))
        val code = appForm(field(secret = true, value = "123456"))
        assertTyped(read(listOf(login, code), state(login)), "someone", "synthetic")
        val other = appForm(username("other"), password("another"))
        assertTyped(read(listOf(login, other), state(login)), "someone", "synthetic")
        assertTyped(read(listOf(login, other), state(other)), "other", "another")
        assertEquals(SaveProblem.UNCLEAR, read(listOf(code), state(login)))
    }

    private fun assertTyped(input: SaveInput, username: String?, password: String) {
        val login = input as TypedLogin
        assertEquals(username, login.username)
        assertEquals(password, login.password)
    }

    @Test
    fun readsALoginAndASignUp() {
        val login = read(appForm(username("someone"), password(" synthetic ")))
        assertTyped(login, "someone", " synthetic ")
        assertEquals(APP, (login as TypedLogin).requester)
        assertNull(login.site)
        assertTyped(read(appForm(username("a"), newPassword("synthetic"), newPassword("synthetic"))), "a", "synthetic")
        val website = read(webForm(input("text", "username", value = "a"), input("password", "new-password", value = "b")))
        assertTyped(website, "a", "b")
        assertEquals(SITE, (website as TypedLogin).site!!.domain)
    }

    @Test
    fun aMissingUsernameIsNoProblem() {
        assertTyped(read(appForm(password("synthetic"))), null, "synthetic")
        assertTyped(read(appForm(username(), password("synthetic"))), null, "synthetic")
        assertTyped(read(appForm(username(" "), password("synthetic"))), null, "synthetic")
    }

    @Test
    fun saysWhyThereIsNoPassword() {
        assertEquals(SaveProblem.EMPTY, read(appForm(username("a"), password(""))))
        assertEquals(SaveProblem.EMPTY, read(appForm(username("a"), password())))
        assertEquals(SaveProblem.HIDDEN, read(appForm(username("a"), password(BULLET.repeat(8)))))
        assertTyped(read(appForm(username("a"), password("a$BULLET"))), "a", "a$BULLET")
        assertEquals(SaveProblem.DIFFERENT, read(appForm(newPassword("a"), newPassword("b"))))
        // An app can clear its form when it is sent.
        assertTyped(read(appForm(newPassword("a"), newPassword())), null, "a")
        assertTyped(read(appForm(newPassword("a"), newPassword(""))), null, "a")
    }

    @Test
    fun aChangedClientStateLeadsNowhere() {
        val username = username("someone")
        val password = password("synthetic")
        val note = field(value = "private")
        val form = appForm(username, password, note)
        assertEquals(SaveProblem.UNCLEAR, read(form, SaveState()))
        assertEquals(SaveProblem.UNCLEAR, read(form, SaveState(username.id, listOf(note.id))))
        assertTyped(read(form, SaveState(note.id, listOf(password.id))), null, "synthetic")
        assertTyped(read(form, SaveState(username.id, listOf(note.id, password.id))), "someone", "synthetic")
        // A form which is not a login any more.
        assertEquals(SaveProblem.UNCLEAR, read(appForm(password, field("smsOTPCode"), newPassword()),
            SaveState(null, listOf(password.id))))
    }

    @Test
    fun readsNoOtherField() {
        val note = field(value = "private")
        read(appForm(username("someone"), password("synthetic"), note))
        verify(note.node, never()).autofillValue
        verify(note.node, never()).text
        val fields = listOf(username("someone"), password("synthetic"))
        answer(appForm(*fields.toTypedArray()))
        fields.forEach { verify(it.node, never()).autofillValue }
    }

    @Test
    fun theClientStateSurvivesTheWayThroughAndroid() {
        val state = SaveState(View(app).autofillId, listOf(View(app).autofillId, View(app).autofillId),
            "token", View(app).autofillId)
        val parcel = android.os.Parcel.obtain()
        parcel.writeBundle(state.toBundle())
        parcel.setDataPosition(0)
        assertEquals(state, SaveState.of(parcel.readBundle(null)))
        parcel.recycle()
    }

    @Test
    fun anUnknownClientStateIsEmpty() {
        val bundle = SaveState(View(app).autofillId, listOf(View(app).autofillId)).toBundle()
        assertEquals(SaveState(), SaveState.of(null))
        assertEquals(SaveState(), SaveState.of(Bundle()))
        assertEquals(SaveState(), SaveState.of(Bundle(bundle).apply { putInt("version", 2) }))
        assertNull(SaveState.of(Bundle(bundle).apply { putString("username", "text") }).username)
        assertEquals(SaveState(), SaveState.of(Bundle(bundle).apply {
            putParcelableArrayList("passwords", arrayListOf(Bundle()))
        }))
    }

    private fun save(structure: AssistStructure?, state: Bundle?): List<String> {
        val request = request(listOfNotNull(structure), state)
        val callback = mock(SaveCallback::class.java)
        ShadowLog.clear()
        PopupService(app).onSaveRequest(request, callback)
        // A second answer would throw.
        verify(callback).onSuccess(any(IntentSender::class.java))
        verifyNoMoreInteractions(callback)
        return ShadowLog.getLogs().map { "${it.msg} ${it.throwable ?: ""}".trim() }
    }

    @Test
    fun aRequestIsAnsweredOnceAndNeverLogged() {
        val form = appForm(username("someone"), password("synthetic"))
        assertEquals(listOf("save requested"), save(form, state(form).toBundle()))
        assertEquals(listOf("save requested"), save(form, null))
        assertEquals(listOf("save requested"), save(null, null))
        val broken = appForm(username("someone"), password("synthetic"))
        val state = state(broken).toBundle()
        `when`(broken.windowNodeCount).thenThrow(IllegalStateException("synthetic"))
        val logs = save(broken, state)
        assertEquals(listOf("save requested"), logs)
        assertTrue(logs.none { "synthetic" in it || "someone" in it })
    }
}
