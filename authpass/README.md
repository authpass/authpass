# AuthPass - Flutter Password Manager

see [../README.md](../README.md) for details.


## Apple releases

`release.sh` builds, signs and uploads on its own — no fastlane, no Xcode step:

```
# Use the correct flutter version from _tools/_flutter_version.sh
_tools/flutter_run.sh clean
_tools/release.sh macos    # or: ios
```

That runs `_tools/build-macos.sh` (archive + export a signed `.pkg`) and then
`_tools/upload-macos.sh` (App Store Connect), with `-ios` counterparts for iOS.
Either script can also be run on its own, with `-t` for the target and `-b` for
the build number.

Signing material comes from `_tools/secrets`, so the blackbox secrets have to
be decrypted first (`blackbox_postdeploy`, or `blackbox_edit_start` per file).
Nothing here can create or renew signing material — see
[../docs/apple-signing.md](../docs/apple-signing.md) for what is stored, and
for the yearly certificate renewal.

### The macOS direct download

The `.zip` for the website and the GitHub release is Developer ID signed and
notarized, which is a different signature from the App Store `.pkg`. Run it
after `build-macos.sh`, from a laptop:

```
_tools/build-macos.sh -t lib/env/production.dart -b 1234
_tools/notarize-macos.sh
```

It re-signs the archive the first command already produced, so the store build
and the download are the same build. Then submits to Apple, waits, staples the
ticket into the bundle and checks the result with `spctl` — the same thing
Gatekeeper does, so a pass means it opens without a right-click.

The zip is named `AuthPass.app-<version>_<build>.zip`, which is the name the
artifact server admits, and gets a `.manifest.json` beside it like every other
release artifact — so `_tools/upload-artifact.sh <the zip>` publishes both, with
no name to repeat. The version and build number in that name are read out of the
app itself; the commit comes from a record `build-macos.sh` leaves beside the
archive, because by the time this runs the tree may have moved.

Not on CI on purpose: notarization is refused for the app-scoped key the
uploaders use and needs a team key, which cannot be limited to one app. It
reads one from `~/.appstoreconnect`, never from the repository.


## Debian apt repository

`.github/workflows/make_deb.yaml` pushes the same `.deb` to two places in
[packagecloud](https://packagecloud.io/authpass/authpass):

* `any/any` works on every Debian based distribution. The install guide uses
  this one.
* `debian/stretch` is what earlier installations have in their apt sources.
  Keep publishing to it, otherwise they stop receiving updates.

Install on Debian, Ubuntu, Linux Mint and derivatives:

```shell
curl -fsSL https://packagecloud.io/install/repositories/authpass/authpass/script.deb.sh | sudo env os=any dist=any bash
sudo apt-get install authpass
```

`os=any dist=any` is required. Without it the script configures the detected
distribution, for example `ubuntu noble`, and nothing is published there.

To check a published build, run this for `debian:trixie`, `ubuntu:noble` and
`linuxmintd/mint22-amd64`. `apt-cache policy` must list the new version from
`https://packagecloud.io/authpass/authpass/any any/main`:

```shell
docker run --rm --platform linux/amd64 debian:trixie bash -c '
  set -e
  apt-get update && apt-get install -y curl ca-certificates gnupg
  curl -fsSL https://packagecloud.io/install/repositories/authpass/authpass/script.deb.sh | env os=any dist=any bash
  apt-get install -y authpass
  apt-cache policy authpass'
```


## Builds for testers

Push a tag, usually on the newest commit of `main`. Its name says who gets the
build:

| Tag | Who gets it |
|---|---|
| `v1.2.3-internal.4` | The internal testers on Google Play |
| `v1.2.3-beta.4` | The external testers on Google Play, TestFlight (iOS and macOS) and the Microsoft Store |
| `v1.2.3` | Nobody. It marks a release, whose store builds the laptop uploads, see below |

```shell
git fetch --tags origin
git tag --list 'v1.2.3-beta.*' # which number is next
git tag v1.2.3-beta.4 origin/main
git push origin v1.2.3-beta.4
```

* The version is the one in `pubspec.yaml`, and `CHANGELOG.md` needs a section
  for it. The testers see those notes, except in the Microsoft Store.
* The tag doesn't change the version in the app. Builds differ by their build
  number, which belongs to the commit. An internal build becomes a beta if its
  commit also gets a beta tag.
* Apple and Google may review a beta first. Microsoft checks every build, for up
  to three business days, and takes no other one meanwhile. The job
  `microsoft-store` then fails. Run it again when the Store is free, for example
  with `gh run rerun <run> --failed`.
* External testers in the Microsoft Store are added by hand, in Partner Center
  under Engage → Customer groups. TestFlight has a public link for each app.
* If TestFlight already has a newer build, uploading an older one fails.
* A beta tag puts nothing on data.authpass.app or web.authpass.app, and nothing
  into the packages for Linux.
* The workflows no longer use the `beta` branch.

## Releasing

One day I have to automate this...

* Write CHANGELOG
  * [`CHANGELOG.md`](./CHANGELOG.md)
  * copy&paste current build to fdroid changelog `../metadata/android/en-US/changelogs/XXX.txt`
* push to `stable` branch `git push origin HEAD:stable` and wait for github builds
  (`tool/train.sh internal` does this push, and the laptop builds below — see
  the header of `../.cux-train.yaml` for the two commands)
  * Generates the Android apks, Windows, Linux, snap and web — but **not** iOS,
    macOS or the Play Store bundle. A `stable` push no longer builds those;
    they are built and uploaded from the laptop:
    ```
    _tools/ship.sh secrets exec --keystore upload --api-key upload -- \
      env FORCE_BUILDNUMBER=<build> _tools/release.sh playstore
    env FORCE_BUILDNUMBER=<build> _tools/release.sh ios
    env FORCE_BUILDNUMBER=<build> _tools/release.sh macos
    ```
    `<build>` is the number CI allocated for the pushed commit
    (`_tools/ship.sh buildnumber get`). If the laptop cannot, `ios.yaml` can
    still be started by hand for both Apple platforms.
  * The macOS **direct download** zip is a local step — see "The macOS direct
    download" above; it re-signs the archive `release.sh macos` just built.
    Notarizing needs a *team* App Store Connect key, so it stays off CI
  * `_tools/upload-artifact.sh /Users/herbert/Downloads/tmp/AuthPass.app-1.7.7_1519.zip`
* create tag called `v1.2.3` and `fdroid-v1.2.3`
* data.authpass.app
  * update `public_html/authpass-data/data/artifacts/stable.txt`
  * run `~/public_html/authpass-data/data/update_stable.sh`
  * update `public_html/authpass-data/data/fdroid-version.txt`
* For standalone Windows updates, promote the [signed installer feed](./_tools/windows/updates/README.md)
  from the matching stable build. The old `appcast.generate.sh` drops the signature.
* Create GitHub Release
  * Create draft with v1.7.7
  * Run `_tools/release/github-release.sh` - this will upload:
    * AuthPass-setup-1.7.7_1519.exe
    * authpass-sideload-1519.apk
    * AuthPass.app-1.7.7-b1519.zip
    * authpass-linux-1.7.7_1519.tar.gz
* Upload Artifacts to [fosshub.com](https://devzone.fosshub.com/dashboard/projects)
  * run `_tools/release/fosshub-release.sh`
* Submit release to
  * https://play.google.com/apps/publish
  * https://appstoreconnect.apple.com/apps
  * [Samsung Apps](https://seller.samsungapps.com/main/sellerMain.as#)
    * https://galaxy.store/authpass
  * [Huawei App Gallery](https://developer.huawei.com/consumer/en/service/josp/agc/index.html)
    * https://appgallery.huawei.com/#/app/C101955193
  * [Amazon Appstore](https://developer.amazon.com/apps-and-games/console/apps/list.html)
    * https://www.amazon.com/CodeUX-design-AuthPass-Password-Manageer/dp/B088X48S61
  * [Microsoft Store](https://partner.microsoft.com/en-us/dashboard/windows/overview)
    * https://www.microsoft.com/store/apps/9P5N6ZNPSFBN
  * Linux PPA - use [authpass/authpass-deb](https://github.com/authpass/authpass-deb)
    ```shell
    docker-compose run bionic ./update.sh focal
    docker-compose run bionic ./update.sh bionic
    ```
  * snapcraft.io is already published to `edge` channel. [release it to stable](https://snapcraft.io/authpass/releases).
  * flathub.com should already be [updated](https://github.com/flathub/app.authpass.AuthPass) automatically daily. [check download](https://flathub.org/apps/details/app.authpass.AuthPass) ... [stats](https://klausenbusk.github.io/flathub-stats/#ref=app.authpass.AuthPass&interval=infinity&downloadType=installs%2Bupdates)

## Resources

* https://mobile-security.gitbook.io/mobile-security-testing-guide/android-testing-guide/0x05f-testing-local-authentication
