#!/bin/bash
# Checks with a signed development build that the app and its AutoFill extension
# accept each other over their socket. The app has to refuse the same signed
# program from any other place, and also from the right place without the key.
# A program without our provisioning profile must not get that key.
#
#   flutter build macos --debug -t lib/env/development.dart
#   _tools/check_mac_peers.sh
#
# Puts a test program into the extension for a moment and starts AuthPass Debug.
# Quit AuthPass Debug before. Creates no passkey. AuthPass cannot answer while it
# asks for Touch ID, so cancel that.
set -euo pipefail
cd "$(dirname "$0")/.."

app=$PWD/build/macos/Build/Products/Debug/AuthPass.app
extension=$app/Contents/PlugIns/AuthPassAutofill.appex
program=$extension/Contents/MacOS/AuthPassAutofill
[[ -x $program ]] || { echo "Build the app first." >&2; exit 1; }
if pgrep -qf "^$app/Contents/MacOS/"; then
  echo "Quit AuthPass Debug first." >&2
  exit 1
fi

work=$(mktemp -d)
pid=
finish() {
  [[ -z $pid ]] || kill "$pid" 2>/dev/null || true
  if [[ -d $work/original.app ]]; then
    rm -rf "$app"
    ditto "$work/original.app" "$app"
  fi
  rm -rf "$work"
}
trap finish EXIT

# By its hash, because a renewed certificate has the same name.
codesign -d --extract-certificates="$work/certificate" "$app" 2>/dev/null
[[ -f $work/certificate0 ]] || { echo "The build is not signed." >&2; exit 1; }
identity=$(shasum -a 1 "$work/certificate0" | cut -d' ' -f1)
codesign -d --entitlements "$work/extension.plist" --xml "$extension" 2>/dev/null
codesign -d --entitlements "$work/app.plist" --xml "$app" 2>/dev/null

cat >"$work/main.swift" <<'SWIFT'
import CryptoKit
import Foundation

@available(macOS 15.0, *)
func run() throws {
  let app = URL(fileURLWithPath: CommandLine.arguments[1])
  let group = Bundle.main.object(forInfoDictionaryKey: "AuthPassAppGroup") as! String
  let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)!
  let strange = CommandLine.arguments.contains("strange-key")
  var socket = try LocalSocket.connect(to: folder.appendingPathComponent(LocalSocket.name).path)
  defer { socket.close() }
  let identifier = String(Bundle.main.bundleIdentifier!.dropLast(".autofill".count))
  guard Peer(identifier: identifier, location: app).isConnected(to: socket.descriptor) else {
    return print("app not recognized")
  }
  // The same app under another name, or anywhere else, is somebody else.
  precondition(!Peer(identifier: identifier + "x", location: app).isConnected(to: socket.descriptor))
  precondition(
    !Peer(identifier: identifier, location: app.appendingPathComponent("x"))
      .isConnected(to: socket.descriptor))
  socket.setTimeout(10)
  let start = ContinuousClock.now
  let key = strange ? SymmetricKey(size: .bits256) : try ConnectionKey.load(accessGroup: group)
  do {
    let answer = try SecureConversation.ask(
      ["method": "vaults", "arguments": [:] as [String: Any]], over: socket, key: key)
    print(answer["vaults"] is [Any] && answer["isOpen"] is Bool ? "accepted" : "unexpected answer")
  } catch LocalSocket.Failure.broken {
    // Closed without an answer, or too slow.
    print(ContinuousClock.now - start < .seconds(9) ? "refused" : "no answer in time")
  } catch {
    print("failed: \(error)")
  }
}
if #available(macOS 15.0, *) {
  do { try run() } catch { print("failed: \(error)") }
}
SWIFT
xcrun swiftc -D DEBUG -target "$(uname -m)-apple-macosx15.0" \
  macos/Shared/*.swift "$work/main.swift" -o "$work/client"

# A stranger who claims our app group, but has no profile for it.
cat >"$work/stranger.swift" <<'SWIFT'
import Foundation

@main struct Stranger {
  static func main() {
    do {
      _ = try ConnectionKey.load(accessGroup: CommandLine.arguments[1])
      print("got the key")
    } catch ConnectionKey.Failure.keychain(let status) {
      print(status == errSecMissingEntitlement ? "refused" : "keychain error \(status)")
    } catch {
      print("failed")
    }
  }
}
SWIFT
xcrun swiftc -parse-as-library -target "$(uname -m)-apple-macosx15.0" \
  macos/Shared/{LocalSocket,SecureConversation}.swift "$work/stranger.swift" -o "$work/stranger"
group=$(plutil -extract AuthPassAppGroup raw "$extension/Contents/Info.plist")
cat >"$work/stranger.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.application-groups</key><array><string>$group</string></array>
</dict></plist>
PLIST
codesign -f -s - --entitlements "$work/stranger.plist" "$work/stranger" 2>/dev/null

ditto "$app" "$work/original.app"
cp "$work/client" "$program"
codesign -f -s "$identity" --entitlements "$work/extension.plist" "$extension"
codesign -f -s "$identity" --entitlements "$work/app.plist" "$app"
ditto "$extension" "$work/AuthPassAutofill.appex"

"$app/Contents/MacOS/AuthPass" >"$work/app.log" 2>&1 &
pid=$!

echo "If AuthPass Debug asks for Touch ID, press Cancel."
end=$((SECONDS + 60))
while ((SECONDS < end)); do
  sleep 0.5
  result=$("$program" "$app" 2>&1 || true)
  [[ $result == "failed: notConnected" || $result == "no answer in time" ]] || break
done
keyless=$("$program" "$app" strange-key 2>&1 || true)
stranger=$("$work/stranger" "$group" 2>&1 || true)
elsewhere=$("$work/AuthPassAutofill.appex/Contents/MacOS/AuthPassAutofill" "$app" 2>&1 || true)
echo "extension: $result"
echo "extension without the key: $keyless"
echo "stranger who wants the key: ${stranger:-did not start}"
echo "same program elsewhere: $elsewhere"
grep -a "\[passkeys\]" "$work/app.log" || true
# In one, because the bash of macOS does not stop at a failed [[ before.
[[ $result == accepted && $keyless == refused && $elsewhere == refused &&
  $stranger != "got the key" ]]
