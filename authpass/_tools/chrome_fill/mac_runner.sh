#!/bin/bash
set -euo pipefail
# Only the disposable project may use the simulated presence driver.
cd "$(dirname "$0")/../.."
project=$PWD
out=${1:?absolute build directory}
bundle=${2:?preview bundle ID}
mode=${3:?chooser mode}
pins=${4:?sample pins}
stage="$out/runner"
mkdir "$stage"
mkdir "$stage/authpass"
for dependency in deps authpass_passkey authpass_totp autofill_shared; do
  ln -s "$PWD/../$dependency" "$stage/$dependency"
done
git ls-files -z -- macos ios/AuthPassAutofill ios/Runner/AutofillIdentityChannel.swift ios/Runner/AutofillOutcomes.swift assets empty_plugins lib hook src pubspec.yaml pubspec.lock l10n.yaml \
  | rsync -a --from0 --files-from=- . "$stage/authpass/"
ln -s "$PWD/_tools" "$stage/authpass/_tools"
cd "$stage/authpass"
flutter pub get --offline --enforce-lockfile
conditions=AUTHPASS_CHROME_PREVIEW
simulate=false
firefox=true
if [[ $mode == --chooser-smoke ]]; then
  firefox=false
  conditions+=" P24_SMOKE"
  simulate=true
fi
ruby -rxcodeproj - "$bundle" "$conditions" <<'RUBY'
project = Xcodeproj::Project.open('macos/Runner.xcodeproj')
runner = project.targets.find { |target| target.name == 'Runner' } or abort 'Missing Runner'
release = runner.build_settings('Release')
release['PRODUCT_BUNDLE_IDENTIFIER'] = ARGV.fetch(0)
release['MACOSX_DEPLOYMENT_TARGET'] = '15.0'
release['SWIFT_ACTIVE_COMPILATION_CONDITIONS'] = ARGV.fetch(1)
project.save
RUBY
# Keep the app's URL schemes and sign-in configuration out of the preview.
plutil -remove CFBundleURLTypes macos/Runner/Info.plist
plutil -remove GIDClientID macos/Runner/Info.plist
flutter build macos --release --no-pub --config-only \
  --dart-define=AUTHPASS_CHROME_BETA=true --dart-define=AUTHPASS_CHROME_TEST="$simulate" \
  --dart-define=AUTHPASS_FIREFOX_PREVIEW="$firefox" \
  --dart-define="$(printf %s "$pins" | base64 -D)" -t lib/env/development.dart
cd macos
pod install --deployment
xcodebuild -quiet -workspace Runner.xcworkspace -scheme Runner -configuration Release \
  -derivedDataPath "$stage/build" -destination 'platform=macOS,arch=arm64' \
  ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO \
  AUTHPASS_MAC_AUTOFILL=NO build
ditto "$stage/build/Build/Products/Release/AuthPass.app" "$out/AuthPass.app"
if [[ $mode == --chooser ]]; then
  # Never ask people to open an editable file inside a signed app bundle.
  mkdir "$out/samples"
  cp -c "$out/AuthPass.app/Contents/Resources/"{personal,work}.kdbx "$out/samples/"
  cp "$project/_tools/chrome_fill/"{sample.mjs,fixture.html,BETA.md} "$project/../LICENSE" "$out/"
fi
