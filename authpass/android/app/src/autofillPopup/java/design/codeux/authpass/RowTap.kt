package design.codeux.authpass

/** The request of a row, while it may still be running. [busy] means that a
 * window already handles it, [open] that this row can still be used. */
internal class RowRequest<P>(val plan: P, val busy: Boolean, val open: Boolean)

internal enum class RowTap {
    IGNORE,
    CONTINUE,

    /** Its request is over, or the row was used before. */
    OLD;

    companion object {
        /** [request] is null if it was replaced. [shown] is the form that the
         * row was made for, as [ShownRows] remembers it, and [actual] the one
         * that Android reports with the tap. */
        fun <P> of(request: RowRequest<P>?, shown: P?, actual: P?): RowTap {
            if (request?.busy == true) return IGNORE
            val open = request?.open == true
            val plan = if (open) request?.plan else shown
            return when {
                plan == null || actual != plan -> IGNORE
                open -> CONTINUE
                else -> OLD
            }
        }
    }
}

/** Lets either a reply or its timeout go on, whichever is first. Neither may do
 * so after the window was closed, because a newer request can be running. */
internal class FirstReply(private val closed: () -> Boolean) {
    private var done = false

    fun claim(): Boolean {
        if (done || closed()) return false
        done = true
        return true
    }
}
