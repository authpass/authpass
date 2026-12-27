# Empty plugins

Some packages bring a plugin AuthPass doesn't use, and pub can't leave out a dependency. An empty package with the same name takes its place, so nothing of the plugin ends up in the app.

| Plugin | Comes with | Replaced in | Why |
| --- | --- | --- | --- |
| `camera_avfoundation` | `flutter_zxing` | all builds | It can record sound. Apple asks for a reason for that, and AuthPass has none. |
| `camera_android_camerax` | `flutter_zxing` | all builds | It adds the permission to record sound. |
| `google_sign_in_android` | `google_sign_in` | F-Droid only | It needs closed libraries of Google, which F-Droid doesn't allow. |

`zx_camera_desktop` works differently, as `zx_camera` is needed on phones. It is a dependency of the app and says `implements: zx_camera` for Linux and Windows, so Flutter takes it instead of the plugin's own code there. AuthPass doesn't scan on the desktop, but it links every plugin, and wouldn't start without the libraries of each:

- Linux: `libjpeg.so.8` of Ubuntu, which Debian and Fedora don't have, and a newer libstdc++ than the one of Red Hat 9.
- Windows: Media Foundation, which the N editions don't have.

`test/desktop_plugins_test.dart` notices if a plugin comes back there. The reader of `flutter_zxing` is still in the desktop apps, but only loads when it is used. On Linux it needs glibc 2.35, so using it there would leave out Red Hat 9, which has 2.34. The app itself needs no more than that.

`flutter_zxing` scans with `zx_camera`. It only keeps the `camera` plugin for its old `ReaderWidget`, which can't be used here. Once `flutter_zxing` drops it, remove both packages and their overrides in `pubspec.yaml`.

`_tools/fdroid-prepare.sh` puts in the one for F-Droid.
