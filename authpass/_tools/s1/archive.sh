#!/bin/bash
# Archive a scratch copy of the real Runner target with S1's test identity,
# Dart entry point and plugin registrant. Never edit the shipping project.
set -euo pipefail
cd "$(dirname "$0")"
out=${1:?pass the build.sh output directory}
work=${2:?pass a fresh absolute scratch directory}
: "${S1_SIGN:?set S1_SIGN to the same identity as build.sh}"
tools=$PWD
[[ $out == /* && $work == /* && ! -e "$work" ]]
fixture="$out/S1 Test/AuthPass.app/Contents"
python3 check_platform.py "$out/S1 Test/AuthPass.app"
export S1_BUNDLE
S1_BUNDLE=$(plutil -extract CFBundleIdentifier raw "$fixture/Info.plist")
mkdir "$work"
(cd ../.. && git archive HEAD macos ios/AuthPassAutofill \
  ios/Runner/AutofillIdentityChannel.swift ios/Runner/AutofillOutcomes.swift) | tar -xf - -C "$work"
mkdir -p "$work/_tools/chrome_fill"
cp ../chrome_fill/{Demo,Host,Presence}.swift "$work/_tools/chrome_fill/"
cp pubspec.yaml main.dart ../../lib/browser/group.dart "$work/"
cp Installer.swift "$work/macos/Flutter/"
cp "$out/app.plist" "$work/macos/Runner/S1.entitlements"
ditto "$fixture/Helpers/S1Bridge.app" "$work/macos/S1Bridge.app"
cp "$fixture/Frameworks/group.dylib" "$work/macos/"
cd "$work"
# Keep the test archive out of production URL scheme registration.
plutil -remove CFBundleURLTypes macos/Runner/Info.plist
plutil -remove GIDClientID macos/Runner/Info.plist
flutter pub get --offline
flutter build macos --release --config-only --no-pub -t main.dart \
  --build-name=1.0.0 --build-number=1
(cd macos && pod install)

# Use Xcode's normal copy phases so the outer seal covers both additions.
ruby -rxcodeproj -e '
project = Xcodeproj::Project.open("macos/Runner.xcodeproj")
runner = project.targets.detect { |t| t.name == "Runner" }
source = runner.source_build_phase.files_references.detect { |f| f.path == "GeneratedPluginRegistrant.swift" }
abort "Unexpected plugin registration" unless source
source.path = "Installer.swift"
release = runner.build_configurations.detect { |c| c.name == "Release" }
release.build_settings.merge!({
  "CODE_SIGN_ENTITLEMENTS" => "Runner/S1.entitlements",
  "CODE_SIGN_IDENTITY" => ENV.fetch("S1_SIGN"),
  "PROVISIONING_PROFILE_SPECIFIER" => "",
  "PRODUCT_BUNDLE_IDENTIFIER" => ENV.fetch("S1_BUNDLE"),
  "MACOSX_DEPLOYMENT_TARGET" => "15.0"
})
{"S1Bridge.app" => "Helpers", "group.dylib" => "Frameworks"}.each do |name, folder|
  phase = runner.new_copy_files_build_phase("Embed S1 #{folder}")
  phase.dst_subfolder_spec = "1"
  phase.dst_path = "Contents/#{folder}"
  phase.add_file_reference(project.main_group.new_file(name))
end
project.save'
xcodebuild -workspace macos/Runner.xcworkspace -scheme Runner \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath "$work/DerivedData" -archivePath "$work/S1.xcarchive" \
  ARCHS=arm64 OTHER_CODE_SIGN_FLAGS=--timestamp=none \
  AUTHPASS_MAC_AUTOFILL=NO archive
app="$work/S1.xcarchive/Products/Applications/AuthPass.app"
python3 "$tools/check_platform.py" "$app"
