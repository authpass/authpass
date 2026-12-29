import Cocoa
import CryptoKit
import FlutterMacOS
import Security

// Only the approved profile survives a restart. No code, pending offer,
// login data, per-launch nonce or presence timestamp goes into the record.
private struct Grant: Codable {
    let app: String
    let signer: Data
    let replies: Data
    let settings: [String: String]
}

// The interactive demo has a stable extension key. Smoke builds have their
// own bundle identifier and generate a separate test key for each build.
private final class GrantStore {
    private let query: [String: Any]
    private let marker: URL
#if P24_SMOKE
    var failNextDelete = false
#endif

    init?() {
        guard let id = Bundle.main.bundleIdentifier,
              let file = Bundle.main.url(forResource: "extension", withExtension: "der"),
              let key = try? Data(contentsOf: file) else { return nil }
        let fingerprint = Data(SHA256.hash(data: key))
        let name = fingerprint.map { String(format: "%02x", $0) }.joined()
        marker = URL.applicationSupportDirectory.appendingPathComponent("reset-" + name)
        query = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: id + ".demo-pairing.v1",
            kSecAttrAccount as String: fingerprint.base64EncodedString()
        ]
    }

    func restore() throws -> Grant? {
        do {
            _ = try Data(contentsOf: marker)
            throw CocoaError(.fileReadCorruptFile)
        } catch CocoaError.fileReadNoSuchFile {
            // Only a missing marker permits a restore.
        }
        var lookup = query
        lookup[kSecReturnData as String] = true
        var value: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = value as? Data else {
            throw CocoaError(.fileReadUnknown)
        }
        return try JSONDecoder().decode(Grant.self, from: data)
    }

    // A failed or interrupted write must not resurrect stale access. This
    // empty marker lives in the Runner sandbox independently of Keychain.
    private func persist(_ operation: () -> Bool) -> Bool {
        do {
            try FileManager.default.createDirectory(at: marker.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try Data().write(to: marker, options: .atomic)
            guard operation() else { return false }
            try FileManager.default.removeItem(at: marker)
            return true
        } catch {
            return false
        }
    }

    func save(_ grant: Grant, update: Bool) -> Bool {
        persist {
            guard let data = try? JSONEncoder().encode(grant) else { return false }
            let values = [kSecValueData as String: data]
            if update {
                return SecItemUpdate(query as CFDictionary, values as CFDictionary) == errSecSuccess
            }
            let item = query.merging(values) { _, value in value }
            return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
        }
    }

    func remove() -> Bool {
        persist {
#if P24_SMOKE
            if failNextDelete {
                failNextDelete = false
                return false
            }
#endif
            let status = SecItemDelete(query as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
    }
}

// Made before AuthPass sees any key from Chrome. Chrome gets only the
// commitment until its own keys are fixed, so neither side can choose a key
// that depends on the other one.
private struct PendingKey {
    let run: String
    let key = Curve25519.KeyAgreement.PrivateKey()

    var app: String { key.publicKey.rawRepresentation.base64EncodedString() }

    var commitment: String {
        let promise = ["AuthPass pairing 2", run, app].joined(separator: "\n")
        return Data(SHA256.hash(data: Data(promise.utf8))).base64EncodedString()
    }
}

private struct Session {
    let app: String
    let code: String
    let signer: Curve25519.Signing.PublicKey
    let replies: SymmetricKey

    init(restoring grant: Grant) throws {
        guard grant.replies.count == 32, Data(base64Encoded: grant.app)?.count == 32 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        app = grant.app
        code = ""
        signer = try Curve25519.Signing.PublicKey(rawRepresentation: grant.signer)
        replies = SymmetricKey(data: grant.replies)
    }

    func grant(_ settings: [String: String]) -> Grant {
        Grant(app: app, signer: signer.rawRepresentation, replies: replies.withUnsafeBytes { Data($0) },
              settings: settings)
    }

    init?(_ args: [String: String], pending: PendingKey) throws {
        guard let run = args["run"], run == pending.run,
              args["commitment"] == pending.commitment, let signing = args["signing"], let box = args["box"],
              let signingBytes = Data(base64Encoded: signing), let boxBytes = Data(base64Encoded: box)
        else { return nil }
        signer = try Curve25519.Signing.PublicKey(rawRepresentation: signingBytes)
        let recipient = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: boxBytes)
        app = pending.app
        let shared = try pending.key.sharedSecretFromKeyAgreement(with: recipient)
        let transcript = ["AuthPass demo 2", run, app, signing, box].joined(separator: "\n")
        func derive(_ label: String) -> SymmetricKey {
            shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(transcript.utf8),
                                          sharedInfo: Data(label.utf8), outputByteCount: 32)
        }
        replies = derive("replies")
        code = derive("compare").withUnsafeBytes { bytes in
            bytes.prefix(4).map { String(format: "%02X", $0) }.joined()
        }
    }

    func verify(_ args: [String: String]) -> Bool {
        guard args["app"] == app, let body = args["body"], let signature = args["signature"],
              let bytes = Data(base64Encoded: signature) else { return false }
        return signer.isValidSignature(bytes, for: Data(body.utf8))
    }

    func seal(_ args: [String: String]) throws -> String? {
        guard args["app"] == app, let body = args["body"], let reply = args["reply"]
        else { return nil }
        return try AES.GCM.seal(Data(reply.utf8), using: replies, authenticating: Data(body.utf8))
            .combined?.base64EncodedString()
    }
}

#if AUTHPASS_CHROME_RELEASE && P24_SMOKE
#error("Simulated authentication must never ship with the registered extension")
#endif

// The page of the extension can start AuthPass with this link. Every website can
// do that too, so it must never do more than show a page. Only takes exactly this
// one, so that others can mean something else later.
private final class LinkOpener: NSObject, FlutterAppLifecycleDelegate {
    private let opened: () -> Void
    // Kept until the app asks, which can be long after it started.
    private var waiting = false

    init(opened: @escaping () -> Void) {
        self.opened = opened
    }

    func handleOpen(_ urls: [URL]) -> Bool {
        let link = "authpass://open/autofill"
        guard urls.contains(where: { $0.absoluteString == link }) else { return false }
        waiting = true
        opened()
        // Others that came along are for somebody else.
        return urls.allSatisfy { $0.absoluteString == link }
    }

    func take() -> Bool {
        defer { waiting = false }
        return waiting
    }
}

@available(macOS 15.0, *)
func registerChromePreview(registry: FlutterPluginRegistry) {
    let registrar = registry.registrar(forPlugin: "ChromeDemo")
    let channel = FlutterMethodChannel(name: "authpass/chrome-demo", binaryMessenger: registrar.messenger)
    let links = LinkOpener { channel.invokeMethod("link", arguments: nil) }
    registrar.addApplicationDelegate(links)
    var session: Session?
    var pending: PendingKey?
    var requested = false
    let presence = Presence()
    let store = GrantStore()
    func lockSession() {
        presence.cancel()
        channel.invokeMethod("lock", arguments: nil)
    }
    for event in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
                  NSWorkspace.screensDidSleepNotification] {
        NSWorkspace.shared.notificationCenter.addObserver(forName: event, object: nil, queue: .main) { _ in
            lockSession()
        }
    }
    channel.setMethodCallHandler { call, result in
        let args = call.arguments as? [String: String] ?? [:]
#if !P24_SMOKE
        let browser = ChromeHost.Browser(rawValue: call.arguments as? String ?? "chrome")
#endif
        switch call.method {
#if P24_SMOKE
        case "smoke":
            result(true)
            return
        case "simulate":
            if let action = call.arguments as? String {
                if action == "session-lock" {
                    lockSession()
                } else if action == "expire" {
                    presence.elapsed += 900_000
                } else if action == "fail-delete" {
                    store?.failNextDelete = true
                } else {
                    presence.next = action
                }
            }
            result(nil)
            return
#else
        case "smoke":
            result(false)
            return
        case "registerHost", "chooseHost", "repairHost", "removeHost":
            guard let browser else { result("failed"); return }
            result(ChromeHost.update(browser,
                remove: call.method == "removeHost", repair: call.method == "repairHost",
                explained: call.method == "chooseHost"))
            return
#endif
        case "openGuide":
#if !P24_SMOKE
            guard let browser, ChromeHost.openGuide(browser) else {
                result(FlutterError(code: "browser", message: nil, details: nil))
                return
            }
#endif
            result(nil)
            return
        case "hostStatus":
#if P24_SMOKE
            result("installed")
#else
            guard let browser else { result("blocked"); return }
            result(ChromeHost.status(browser).rawValue)
#endif
            return
        case "takeLink":
            result(links.take())
            return
        case "configured":
            result(presence.configured)
            return
        case "elapsed":
            result(presence.elapsed)
            return
        case "authenticate":
            guard let reason = call.arguments as? String, !reason.isEmpty else {
                result(false)
                return
            }
            presence.check(reason: reason) { result($0) }
            return
        case "cancelAuthentication":
            presence.cancel()
            result(nil)
            return
        case "commit":
            guard let run = args["run"] else { result(nil); return }
            let key = PendingKey(run: run)
            pending = key
            result(key.commitment)
            return
        case "offer":
            session = pending.flatMap { try? Session(args, pending: $0) }
            // Each key belongs to a single pairing.
            if session != nil { pending = nil }
            result(session.map { ["app": $0.app, "code": $0.code] })
            return
        case "restore":
            guard let store else { result(nil); return }
            do {
                guard let grant = try store.restore() else { result([String: String]()); return }
                session = try Session(restoring: grant)
                var settings = grant.settings
                settings["app"] = grant.app
                result(settings)
            } catch {
                result(nil)
            }
            return
        case "remember", "update":
            guard let session, let store, args["app"] == session.app else {
                result(false)
                return
            }
            result(store.save(session.grant(args), update: call.method == "update"))
            return
        case "verify":
            result(session?.verify(args) ?? false)
            return
        case "seal":
            result(try? session?.seal(args))
            return
        case "forget":
            session = nil
            pending = nil
            result(store?.remove() == true)
            return
        default:
            break
        }
        if call.method == "activate" {
            requested = true
            NSApp.unhide(nil)
            NSApp.activate(ignoringOtherApps: true)
            NSApp.windows.first?.makeKeyAndOrderFront(nil)
            // While the cursor is in a password field, macOS doesn't let another
            // app come to the front by itself. Opening it still works. The window
            // is on top in any case, even if it doesn't get the keyboard.
            NSApp.windows.first?.orderFrontRegardless()
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.addsToRecentItems = false
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL,
                                               configuration: configuration) { _, _ in
                // The request can have ended before macOS got to this.
                DispatchQueue.main.async {
                    if !requested { NSApp.hide(nil) }
                }
            }
        } else if call.method == "dismiss" {
            requested = false
            NSApp.hide(nil)
        }
        result(nil)
    }
}
