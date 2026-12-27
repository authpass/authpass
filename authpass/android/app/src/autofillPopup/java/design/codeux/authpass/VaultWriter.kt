package design.codeux.authpass

import io.flutter.plugin.common.MethodChannel

/** Who may write the vault now. Never two engines, or one would overwrite the
 * changes of the other. */
internal sealed interface VaultWriter {
    /** The app has a vault open, so only the app may save it. */
    class Launcher(val channel: MethodChannel) : VaultWriter

    /** No vault is open in the app. A new window may open and save one. */
    object Window : VaultWriter

    /** The app holds a vault but is locked, or runs twice, or something else is
     * being saved. */
    object Nobody : VaultWriter
}

/** An activity that must not be closed while it saves a vault. */
internal interface VaultSaver {
    val saving: Boolean
}
