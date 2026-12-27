# Empty plugins

Some packages bring a plugin AuthPass doesn't use, and pub can't leave out a dependency. An empty package with the same name takes its place, so nothing of the plugin ends up in the app.

| Plugin | Comes with | Replaced in | Why |
| --- | --- | --- | --- |
| `camera_avfoundation` | `flutter_zxing` | all builds | It can record sound. Apple asks for a reason for that, and AuthPass has none. |
| `camera_android_camerax` | `flutter_zxing` | all builds | It adds the permission to record sound. |
| `google_sign_in_android` | `google_sign_in` | F-Droid only | It needs closed libraries of Google, which F-Droid doesn't allow. |

`flutter_zxing` scans with `zx_camera`. It only keeps the `camera` plugin for its old `ReaderWidget`, which can't be used here. Once `flutter_zxing` drops it, remove both packages and their overrides in `pubspec.yaml`.

`_tools/fdroid-prepare.sh` puts in the one for F-Droid.
