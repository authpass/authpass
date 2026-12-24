import Cocoa
import FlutterMacOS

/// Receives new passkeys from the AutoFill extension and has the Dart code of
/// the app save them, see lib/autofill/mac_passkeys.dart.
///
/// Whoever connects has to be the extension inside this app. Nothing is read
/// from anybody else. Never log what a request contains.
@available(macOS 15.0, *)
final class PasskeyListener {
  private static let channelName = "design.codeux.authpass/mac_passkeys"
  /// The app can be open twice. Only the first one listens.
  private static let lockName = "app.sock.lock"

  private static var shared: PasskeyListener?

  private let channel: FlutterMethodChannel
  private let folder: URL
  private let extensionPeer: Peer
  private var lock: Int32 = -1
  private var source: DispatchSourceRead?
  private let connections = DispatchQueue(
    label: "design.codeux.authpass.passkeys", attributes: .concurrent)

  static func register(with messenger: FlutterBinaryMessenger) {
    guard let provider = AutofillIdentityChannel.provider,
      let app = Bundle.main.bundleIdentifier
    else { return }
    let listener = PasskeyListener(
      channel: FlutterMethodChannel(name: channelName, binaryMessenger: messenger),
      folder: provider.folder,
      extensionPeer: Peer(identifier: app + ".autofill", location: provider.bundle.bundleURL))
    shared = listener
    // Dart asks once it can answer.
    listener.channel.setMethodCallHandler { [weak listener] call, result in
      guard call.method == "listen" else { return result(FlutterMethodNotImplemented) }
      listener?.listen()
      result(nil)
    }
  }

  private init(channel: FlutterMethodChannel, folder: URL, extensionPeer: Peer) {
    self.channel = channel
    self.folder = folder
    self.extensionPeer = extensionPeer
  }

  private func listen() {
    guard source == nil else { return }
    if lock < 0 {
      let path = folder.appendingPathComponent(Self.lockName).path
      lock = open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
    }
    guard lock >= 0, flock(lock, LOCK_EX | LOCK_NB) == 0,
      let socket = try? LocalSocket.listen(
        at: folder.appendingPathComponent(LocalSocket.name).path)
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
      self.connections.async { self.answer(client) }
    }
    source.resume()
    self.source = source
  }

  private func answer(_ client: LocalSocket) {
    client.setTimeout(5)
    guard extensionPeer.isConnected(to: client.descriptor) else {
      NSLog("[passkeys] refused a connection which is not the AutoFill extension")
      return client.close()
    }
    guard let question = try? client.receive(), let method = question["method"] as? String,
      ["vaults", "create"].contains(method)
    else { return client.close() }
    let arguments = (question["arguments"] as? [String: Any])?.mapValues(Self.toDart)
    DispatchQueue.main.async {
      self.channel.invokeMethod(method, arguments: arguments) { answer in
        self.connections.async {
          let fields = (answer as? [String: Any])?.mapValues(Self.fromDart)
          try? client.send(fields ?? ["error": "failed"])
          client.close()
        }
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
