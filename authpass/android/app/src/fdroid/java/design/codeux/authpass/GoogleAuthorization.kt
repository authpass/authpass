package design.codeux.authpass

import io.flutter.embedding.engine.FlutterEngine

/**
 * F-Droid builds don't offer Google Drive, and must not need Google Play
 * services. The other builds have the real one in `src/googlePlay`.
 */
object GoogleAuthorization {
    @JvmStatic
    @Suppress("UNUSED_PARAMETER")
    fun addTo(engine: FlutterEngine) {
    }
}
