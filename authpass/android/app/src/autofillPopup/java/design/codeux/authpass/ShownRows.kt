package design.codeux.authpass

private const val REQUESTS = 4
private const val LOGIN_MS = 10 * 60_000L

/** Android keeps showing rows after their request expired, and nobody can
 * replace or remove them. This is what a tap on one of them still needs. It
 * holds no titles, usernames or passwords, and a hash of the login only for a
 * while. Rows from before the process ended are unknown.
 * The app with the form has these rows too, so a tap proves no intent. */
internal class ShownRows<P> {
    /** [login] is null for Search and Unlock, or once it was forgotten. */
    class Row<P>(val plan: P, val login: String?)

    private class Request<P>(val plan: P, var logins: Map<String, String?>, val shown: Long)

    // Every field that gets the focus makes a request, so a few logins can be
    // on screen in different apps.
    private val requests = ArrayDeque<Request<P>>()

    /** [logins] has the token of each row, with the hash of its login. */
    fun add(plan: P, logins: Map<String, String?>, now: Long) {
        requests.addLast(Request(plan, logins, now))
        if (requests.size > REQUESTS) requests.removeFirst()
    }

    fun find(token: String?, now: Long): Row<P>? {
        val request = requests.firstOrNull { token in it.logins } ?: return null
        return Row(request.plan, request.logins[token].takeIf { now - request.shown < LOGIN_MS })
    }

    /** The rows still lead to the search or the unlock. */
    fun forgetLogins() = requests.forEach { request ->
        request.logins = request.logins.mapValues { null }
    }
}
