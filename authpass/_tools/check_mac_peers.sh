#!/bin/bash
# Checks with a signed development build that the app and its AutoFill extension
# accept each other over their socket, and that the app refuses the same signed
# program from any other place.
#
#   flutter build macos --debug -t lib/env/development.dart
#   _tools/check_mac_peers.sh
#
# Puts a test program into the extension for a moment and starts AuthPass Debug.
# Quit AuthPass Debug before. Creates no passkey.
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
import Foundation

@available(macOS 15.0, *)
func run() throws {
  let app = URL(fileURLWithPath: CommandLine.arguments[1])
  let group = Bundle.main.object(forInfoDictionaryKey: "AuthPassAppGroup") as! String
  let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)!
  let socket = try LocalSocket.connect(to: folder.appendingPathComponent(LocalSocket.name).path)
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
  do {
    try socket.send(["method": "vaults", "arguments": [:] as [String: Any]])
    let answer = try socket.receive()
    print(answer["vaults"] is [Any] && answer["isOpen"] is Bool ? "accepted" : "unexpected answer")
  } catch {
    print("refused")
  }
}
if #available(macOS 15.0, *) {
  do { try run() } catch { print("failed: \(error)") }
}
SWIFT
xcrun swiftc -D DEBUG -target "$(uname -m)-apple-macosx15.0" \
  macos/Shared/{PeerCheck,LocalSocket}.swift "$work/main.swift" -o "$work/client"

ditto "$app" "$work/original.app"
cp "$work/client" "$program"
codesign -f -s "$identity" --entitlements "$work/extension.plist" "$extension"
codesign -f -s "$identity" --entitlements "$work/app.plist" "$app"
ditto "$extension" "$work/AuthPassAutofill.appex"

"$app/Contents/MacOS/AuthPass" >"$work/app.log" 2>&1 &
pid=$!

for _ in {1..40}; do
  sleep 0.5
  result=$("$program" "$app" 2>&1 || true)
  [[ $result == "failed: notConnected" ]] || break
done
elsewhere=$("$work/AuthPassAutofill.appex/Contents/MacOS/AuthPassAutofill" "$app" 2>&1 || true)
echo "extension: $result"
echo "same program elsewhere: $elsewhere"
grep -a "\[passkeys\]" "$work/app.log" || true
[[ $result == accepted && $elsewhere == refused ]]
