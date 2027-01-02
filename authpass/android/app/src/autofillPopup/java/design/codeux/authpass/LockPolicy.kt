package design.codeux.authpass

// Seconds on disk and over the channel. The monotonic clock uses milliseconds.
// An [idle] of -1 never locks, and a [reuse] of -1 lasts until the lock.
internal data class LockPolicy(val idle: Int = 300, val reuse: Int = -1) {
    companion object {
        val idleOptions = listOf(0, 60, 300, 900, 1800, -1)
        val reuseOptions = listOf(0, 30, 60, 300, -1)
    }

    init {
        require(idle in idleOptions && reuse in reuseOptions)
    }

    fun idleDeadline(lastInput: Long, visible: Boolean): Long = when {
        idle < 0 || (idle == 0 && visible) -> Long.MAX_VALUE
        else -> lastInput + idle * 1000L
    }

    // Another app can request rows before Android delivers onStop.
    val allowsReuse get() = idle != 0 && reuse != 0

    fun reuseDeadline(now: Long, lockAt: Long) = when {
        !allowsReuse -> now
        reuse < 0 -> lockAt
        else -> minOf(now + reuse * 1000L, lockAt)
    }

    // A cold picker has no activity once the fill result has been delivered.
    fun pickerDeadline(now: Long) = reuseDeadline(now, idleDeadline(now, visible = false))
}

// A request can begin before onStop gives the launcher a reuse deadline.
// Later foreground transitions must never extend an existing menu.
internal class MenuExpiry(limit: Long) {
    var expires = limit
        private set

    fun shorten(deadline: Long): Boolean {
        if (deadline >= expires) return false
        expires = deadline
        return true
    }
}
