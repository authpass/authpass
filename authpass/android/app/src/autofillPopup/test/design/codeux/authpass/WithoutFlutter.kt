package io.flutter.embedding.android

import android.view.View
import io.flutter.embedding.engine.FlutterEngine
import org.mockito.ArgumentMatchers.any
import org.mockito.ArgumentMatchers.anyBoolean
import org.mockito.ArgumentMatchers.anyInt
import org.mockito.Mockito.`when`
import org.mockito.Mockito.mock

/** The window of Flutter, with [engine] and without Dart. It is in the package of
 * Flutter, because only that can replace what starts Dart. */
internal fun FlutterFragment.withoutFlutter(engine: FlutterEngine): FlutterFragment = apply {
    val delegate = mock(FlutterActivityAndFragmentDelegate::class.java)
    `when`(delegate.flutterEngine).thenReturn(engine)
    `when`(delegate.onCreateView(any(), any(), any(), anyInt(), anyBoolean())).thenAnswer { View(context) }
    setDelegateFactory { delegate }
}
