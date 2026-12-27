package design.codeux.authpass

import android.app.KeyguardManager
import android.app.assist.AssistStructure
import android.content.ComponentName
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
import android.util.Pair
import android.view.View
import android.view.ViewStructure
import android.view.autofill.AutofillId
import android.view.autofill.AutofillValue
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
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
@Config(sdk = [34], application = PopupApplication::class, shadows = [TrustedChrome::class])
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
            `when`(html.attributes).thenReturn(attributes.map { Pair(it.key, it.value) })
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
    ) = field(
        secret = type == "password", value = value, tag = "input", visible = visible,
        attributes = mapOf("type" to type, "autocomplete" to autocomplete, "name" to name,
            "computed-autofill-hints" to prediction),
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
        assertRefused(webForm(username, new, form = "change-password"))
        assertRefused(webForm(username, new, form = "resetPassword"))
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

    // Answers

    // Before the lines with `when`, because Mockito can't create a mock inside of one.
    private fun contexts(structure: AssistStructure?): List<FillContext> {
        if (structure == null) return emptyList()
        val context = mock(FillContext::class.java)
        `when`(context.structure).thenReturn(structure)
        return listOf(context)
    }

    private fun answer(structure: AssistStructure, flags: Int = 0, flutter: () -> Unit = {}): FillResponse? {
        val contexts = contexts(structure)
        val request = mock(FillRequest::class.java)
        `when`(request.fillContexts).thenReturn(contexts)
        `when`(request.flags).thenReturn(flags)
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
        assertNull(answer(appForm(username())))
        assertNull(answer(appForm(field("smsOTPCode"))))
    }

    // Requests to save

    private fun state(structure: AssistStructure) = plan(structure)!!.let {
        SaveState(it.username, listOfNotNull(it.password, it.repeated))
    }

    private fun read(structure: AssistStructure, state: SaveState = state(structure)) =
        app.typedLogin(structure, state)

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
        assertEquals(SaveProblem.DIFFERENT, read(appForm(newPassword("a"), newPassword())))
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
        val contexts = contexts(structure)
        val request = mock(SaveRequest::class.java)
        `when`(request.fillContexts).thenReturn(contexts)
        `when`(request.clientState).thenReturn(state)
        val callback = mock(SaveCallback::class.java)
        ShadowLog.clear()
        PopupService(app).onSaveRequest(request, callback)
        // Nothing gets saved yet, so it must not say so.
        verify(callback).onFailure(any())
        verify(callback, never()).onSuccess()
        return ShadowLog.getLogs().map { "${it.msg} ${it.throwable ?: ""}".trim() }
    }

    @Test
    fun aRequestIsAnsweredOnceAndNeverLogged() {
        val form = appForm(username("someone"), password("synthetic"))
        assertEquals(listOf("save typed"), save(form, state(form).toBundle()))
        assertEquals(listOf("save UNCLEAR"), save(form, null))
        assertEquals(listOf("save UNCLEAR"), save(null, null))
        val broken = appForm(username("someone"), password("synthetic"))
        val state = state(broken).toBundle()
        `when`(broken.windowNodeCount).thenThrow(IllegalStateException("synthetic"))
        val logs = save(broken, state)
        assertEquals(listOf("save UNCLEAR"), logs)
        assertTrue(logs.none { "synthetic" in it || "someone" in it })
    }
}
