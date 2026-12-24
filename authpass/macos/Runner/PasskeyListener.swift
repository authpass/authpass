import Cocoa
import CryptoKit
import FlutterMacOS

/// Receives new passkeys from the AutoFill extension and has the Dart code of
/// the app save them, see lib/autofill/mac_passkeys.dart.
///
/// Whoever asks has to be the extension inside this app, see `SecureConversation`.
/// Never log what a request contains.
@available(macOS 15.0, *)
final class PasskeyListener {
  private static let channelName = "design.codeux.authpass/mac_passkeys"
  /// The app can be open twice. Only the first one listens.
  private static let lockName = "app.sock.lock"
  /// Seconds for sending or receiving one message.
  private static let messageTime = 5
  /// Seconds. Longer than the extension waits.
  private static let answerTime = 330.0

  private static var shared: PasskeyListener?

  private let channel: FlutterMethodChannel
  private let folder: URL
  private let group: String
  private let extensionPeer: Peer
  private var lock: Int32 = -1
  private var source: DispatchSourceRead?
  /// Which file on disk is our socket.
  private var file: ino_t?
  private var key: SymmetricKey?
  private let connections = DispatchQueue(
    label: "design.codeux.authpass.passkeys", attributes: .concurrent)

  static func register(with messenger: FlutterBinaryMessenger) {
    guard let provider = AutofillIdentityChannel.provider,
      let app = Bundle.main.bundleIdentifier
    else { return }
    let listener = PasskeyListener(
      channel: FlutterMethodChannel(name: channelName, binaryMessenger: messenger),
      folder: provider.folder, group: provider.group,
      extensionPeer: Peer(identifier: app + ".autofill", location: provider.bundle.bundleURL))
    shared = listener
    // Dart asks once it can answer, and whenever the user returns to the app.
    listener.channel.setMethodCallHandler { [weak listener] call, result in
      guard call.method == "listen" else { return result(FlutterMethodNotImplemented) }
      listener?.listen()
      result(nil)
    }
  }

  private init(channel: FlutterMethodChannel, folder: URL, group: String, extensionPeer: Peer) {
    self.channel = channel
    self.folder = folder
    self.group = group
    self.extensionPeer = extensionPeer
  }

  private func listen() {
    let path = folder.appendingPathComponent(LocalSocket.name).path
    if source != nil {
      // Somebody may have deleted or replaced the socket or the key. Then the
      // extension cannot reach us.
      if file != nil, file == Self.inode(of: path), isKeyCurrent { return }
      source?.cancel()
      source = nil
    }
    if lock < 0 {
      lock = open(
        folder.appendingPathComponent(Self.lockName).path,
        O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
    }
    guard lock >= 0, flock(lock, LOCK_EX | LOCK_NB) == 0,
      let key = try? ConnectionKey.loadOrCreate(accessGroup: group),
      let socket = try? LocalSocket.listen(at: path)
    else {
      return NSLog("[passkeys] cannot listen for the AutoFill extension")
    }
    let source = DispatchSource.makeReadSource(
      fileDescriptor: socket.descriptor, queue: connections)
    source.setEventHandler { [weak self] in
      let descriptor = accept(socket.descriptor, nil, nil)
      guard descriptor >= 0 else { return }
      _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
      let client = LocalSocket(descriptor: descriptor)
      client.ignoreSignal()
      guard let self else { return client.close() }
      self.connections.async { self.answer(client, key) }
    }
    source.setCancelHandler { socket.close() }
    source.resume()
    self.source = source
    file = Self.inode(of: path)
    self.key = key
  }

  /// Only a missing or another key counts. The keychain can also be out of reach
  /// for a moment, and that must not end a connection which works.
  private var isKeyCurrent: Bool {
    do {
      return try ConnectionKey.load(accessGroup: group) == key
    } catch ConnectionKey.Failure.keychain(let status) {
      return status != errSecItemNotFound && status != errSecDecode
    } catch {
      return true
    }
  }

  private static func inode(of path: String) -> ino_t? {
    var info = stat()
    return lstat(path, &info) == 0 ? info.st_ino : nil
  }

  private func answer(_ connection: LocalSocket, _ key: SymmetricKey) {
    var client = connection
    client.setTimeout(Self.messageTime)
    guard extensionPeer.isConnected(to: client.descriptor) else {
      NSLog("[passkeys] refused a connection which is not the AutoFill extension")
      return client.close()
    }
    guard let (question, conversation) = try? SecureConversation.listen(on: client, key: key),
      let method = question["method"] as? String,
      ["vaults", "create"].contains(method)
    else { return client.close() }
    let arguments = (question["arguments"] as? [String: Any])?.mapValues(Self.toDart)
    DispatchQueue.main.async {
      // Only used on the main thread, so the connection is closed once.
      var isWaiting = true
      self.channel.invokeMethod(method, arguments: arguments) { answer in
        guard isWaiting else { return }
        isWaiting = false
        self.connections.async {
          let fields = (answer as? [String: Any])?.mapValues(Self.fromDart)
          try? conversation.answer(fields ?? ["error": "failed"], within: Self.messageTime)
          connection.close()
        }
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + Self.answerTime) {
        guard isWaiting else { return }
        isWaiting = false
        connection.close()
      }
    }
  }

  // Flutter has a type of its own for bytes.

  private static func toDart(_ value: Any) -> Any {
    switch value {
    case let bytes as Data: return FlutterStandardTypedData(bytes: bytes)
    case let list as [Any]: return list.map(toDart)
    default: return value
    }
  }

  private static func fromDart(_ value: Any) -> Any {
    (value as? FlutterStandardTypedData)?.data ?? value
  }
}
