package design.codeux.authpass

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class UnmarkedPasswordTest {
    private val login = listOf(listOf("login", "login"))
    private val username = WebField("text", names = listOf("username", "username", "Username", ""))
    private val password = WebField("password", names = listOf("password", "password", "Password", ""))

    private fun accepts(vararg fields: WebField, forms: List<List<String>> = login) =
        unmarkedPasswordLogin(forms, fields.toList())

    @Test
    fun acceptsALoginWithoutAutocomplete() {
        // Like https://the-internet.herokuapp.com/login in Chromium.
        val unknown = setOf("", "UNKNOWN_TYPE")
        assertTrue(accepts(username.copy(predictions = unknown), password.copy(predictions = unknown)))
        assertTrue(accepts(password))
        assertTrue(accepts(password, forms = emptyList()))
    }

    @Test
    fun acceptsOtherSignsOfALogin() {
        assertTrue(accepts(username, password.copy(hints = setOf("off"))))
        assertTrue(accepts(username, password.copy(predictions = setOf("PASSWORD", "NO_SERVER_DATA"))))
        assertTrue(accepts(username.copy(hints = setOf("username", "webauthn")), password))
        assertTrue(accepts(WebField("email", setOf("email"), listOf("email")), password))
        assertTrue(accepts(username, password, WebField("checkbox", names = listOf("remember"))))
        // Ruby on Rails with Devise.
        assertTrue(accepts(username, password, forms = listOf(listOf("new_user"))))
    }

    @Test
    fun rejectsRegistration() {
        assertFalse(accepts(username, password.copy(hints = setOf("new-password"))))
        for (prediction in listOf("NEW_PASSWORD", "PROBABLY_NEW_PASSWORD", "ACCOUNT_CREATION_PASSWORD")) {
            assertFalse(accepts(username, password.copy(predictions = setOf("PASSWORD", prediction))))
        }
        for (form in listOf("signup", "sign-up-form", "signUp", "registration", "register_form", "createAccount")) {
            assertFalse(form, accepts(username, password, forms = listOf(listOf(form))))
        }
        assertFalse(accepts(WebField("email"), WebField("text", names = listOf("full_name")), password))
        assertFalse(accepts(WebField("select-one", names = listOf("country")), password))
        assertFalse(accepts(WebField("text", setOf("given-name")), password))
    }

    @Test
    fun rejectsChangeAndResetForms() {
        for (name in listOf("new_password", "newPassword", "newpassword", "confirm-password",
            "Repeat password", "password_confirmation", "Create a password")) {
            assertFalse(name, accepts(password.copy(names = listOf(name))))
        }
        for (form in listOf("change-password", "resetPassword", "password_reset")) {
            assertFalse(form, accepts(password, forms = listOf(listOf(form))))
        }
        assertFalse(accepts(password.copy(predictions = setOf("CONFIRMATION_PASSWORD"))))
    }

    @Test
    fun rejectsOneTimeCodes() {
        assertFalse(accepts(username, password.copy(hints = setOf("one-time-code"))))
        assertFalse(accepts(WebField("text", setOf("one-time-code")), password))
        assertFalse(accepts(WebField("text", predictions = setOf("ONE_TIME_CODE")), password))
        assertFalse(accepts(password.copy(predictions = setOf("ONE_TIME_CODE"))))
        assertFalse(accepts(password.copy(predictions = setOf("CREDIT_CARD_VERIFICATION_CODE"))))
        for (name in listOf("otp", "user_otp", "verificationCode", "Security code", "one-time password", "totp")) {
            assertFalse(name, accepts(password.copy(names = listOf(name))))
            assertFalse(name, accepts(WebField("text", names = listOf(name)), password))
        }
    }

    @Test
    fun rejectsSeveralPasswordsOrForms() {
        assertFalse(accepts(username, password, password))
        // The caller also passes hidden fields, such as the next step of a form.
        assertFalse(accepts(password, password.copy(hints = setOf("current-password"))))
        assertFalse(accepts(username, password, forms = login + login))
        assertFalse(accepts(username))
    }
}
