# AuthPass usage statistics

Native releases with a Matomo endpoint use site 2 on stats.codeux.dev. In
Preferences, **Share usage statistics** is on by default for new and existing
profiles. Turning it off closes the sender immediately. Turning it back on
requires a successful settings write and starts a fresh session. No events
are saved for later delivery. A failed settings write leaves the sender off
for this session and shows a retry button. The profile stores its opt-out
in a separate `analytics-disabled` file. Each sender checks this marker
before transmission so another engine cannot undo an opt-out by saving
an older settings snapshot.

Web, F-Droid, development, Test Driver, Firebase Test Lab and the iOS
simulator do not report. Keep analytics out of the credential provider.
The public website uses its own site 6. A click through to the web vault
is the last thing the website measures. Do not join website and app users.

## Visit dimensions

The IDs below are configured for the native app. Older releases already
supply dimension 1. Adding a dimension does not populate historical visits.

| ID | Name | Value |
| --- | --- | --- |
| 1 | platform | Operating system |
| 2 | buildnumber | Numeric package build |
| 3 | App version | Three-part version |
| 4 | Distribution | Known store or package marker, otherwise the Flutter build variant |
| 5 | Release track | stable, beta, development or unknown |
| 6 | Architecture | CPU family reported by the Dart runtime, or unknown |

The release scripts source `authpass/_tools/analytics-flags.sh`. Branches
outside the short allowlist and local builds without a ref use unknown.
The track describes the build branch. An artifact can be promoted later.
A sandbox iOS receipt is labelled ios-sandbox and can include TestFlight.
The Mac ZIP and store package reuse one archive. Linux archives and Debian
packages also share a build. Recognized Snap and Flatpak environments have
their own labels. Download mirrors and actual store approvals cannot be
deduced from these values.

## Reading the reports

Use Events → app → launch for first recorded launches, upgrades, downgrades
and repeat starts. The comparison uses the profile's previous build number.
A reset profile can look new. Android AutoFill picker requests can start
a separate Flutter engine and count as launches. The random visit ID is
local to each analytics instance, so
visitor counts are unsuitable for counting unique people or retention.

* Onboarding records a choice. Vault creation and opening record success.
  An unlock attempt, a Quick Unlock attempt and a file open are different
  operations. One Quick Unlock can open multiple files.
* AutoFill setup requests and provider state changes are separate.
  Android match and selection events describe the picker. On iOS the
  mirror result describes preparation of the extension's local copy.
  Neither confirms a successful login or a fill by the extension.
* Timings are ranges. Error events contain the reporting source only.
  Offline requests and events during initialization can be lost. There
  is no retry queue. Only a pending startup duration is held during setup.

## Verification

Run `flutter test test/analytics_test.dart` from `authpass/`. The tests use
a mock HTTP client. Keep all test traffic away from production. When adding
a metric, verify the final request body with synthetic sensitive strings
and add a negative test for disabled analytics. Regenerate localization
and the built_value serializer when changing preferences.
