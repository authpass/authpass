import CryptoKit
import Foundation
import Security

/// A secret which only the app and its extension can read.
///
/// The keychain hands it to programs whose signature and provisioning profile
/// name our app group. Pretending to be one of them, as `Peer` explains, does not
/// help: the secret never leaves the real one.
enum ConnectionKey {
  private static let service = "design.codeux.authpass.connection"
  private static let account = "v1"

  enum Failure: Error, Equatable {
    case keychain(OSStatus)
  }

  /// For the extension. The app makes the key before it listens.
  static func load(accessGroup: String) throws -> SymmetricKey {
    var query = item(accessGroup)
    query[kSecReturnData] = true
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    guard status == errSecSuccess else { throw Failure.keychain(status) }
    guard let data = result as? Data, data.count == 32 else {
      throw Failure.keychain(errSecDecode)
    }
    return SymmetricKey(data: data)
  }

  /// For the app.
  static func loadOrCreate(accessGroup: String) throws -> SymmetricKey {
    do {
      return try load(accessGroup: accessGroup)
    } catch Failure.keychain(let status)
      where status == errSecItemNotFound || status == errSecDecode
    {
      if status == errSecDecode {
        // Damaged. It protects nothing which is stored, so a new one will do.
        SecItemDelete(item(accessGroup) as CFDictionary)
      }
      var new = item(accessGroup)
      new[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
      new[kSecValueData] = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
      let status = SecItemAdd(new as CFDictionary, nil)
      // Another copy of the app can be faster.
      guard status == errSecSuccess || status == errSecDuplicateItem else {
        throw Failure.keychain(status)
      }
      return try load(accessGroup: accessGroup)
    }
  }

  private static func item(_ accessGroup: String) -> [CFString: Any] {
    [
      kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account,
      kSecAttrAccessGroup: accessGroup, kSecUseDataProtectionKeychain: true,
    ]
  }
}

/// One question and one answer, readable and writable only with the key.
///
/// The app starts with a random number and the extension adds its own. Both go
/// into the keys of this conversation, so a recorded question or answer is
/// worthless in any other. Whoever sits in between can only pass it on or drop it.
struct SecureConversation {
  private static let randomLength = 32

  private let socket: LocalSocket
  private let questionKey: SymmetricKey
  private let answerKey: SymmetricKey

  private init(_ socket: LocalSocket, _ key: SymmetricKey, app: Data, extension other: Data) {
    self.socket = socket
    func derive(_ purpose: String) -> SymmetricKey {
      HKDF<SHA256>.deriveKey(
        inputKeyMaterial: key, salt: app + other, info: Data("authpass \(purpose) v1".utf8),
        outputByteCount: 32)
    }
    questionKey = derive("question")
    answerKey = derive("answer")
  }

  /// The extension's side. Throws unless the real app answered this question.
  static func ask(
    _ question: [String: Any], over socket: LocalSocket, key: SymmetricKey
  ) throws -> [String: Any] {
    let app = try socket.receive()
    guard app.count == randomLength else { throw LocalSocket.Failure.broken }
    let own = random()
    let conversation = SecureConversation(socket, key, app: app, extension: own)
    try socket.send(own + seal(question, with: conversation.questionKey))
    return try open(socket.receive(), with: conversation.answerKey)
  }

  /// The app's side. Throws unless the real extension asked, just now.
  static func listen(
    on socket: LocalSocket, key: SymmetricKey
  ) throws -> (question: [String: Any], conversation: SecureConversation) {
    let own = random()
    try socket.send(own)
    let message = try socket.receive()
    guard message.count > randomLength else { throw LocalSocket.Failure.broken }
    let conversation = SecureConversation(
      socket, key, app: own, extension: Data(message.prefix(randomLength)))
    let question = try open(
      Data(message.dropFirst(randomLength)), with: conversation.questionKey)
    return (question, conversation)
  }

  /// The time starts now. Saving the passkey may have taken longer than the
  /// question was given.
  func answer(_ message: [String: Any], within seconds: Int) throws {
    var socket = socket
    socket.setTimeout(seconds)
    try socket.send(Self.seal(message, with: answerKey))
  }

  private static func random() -> Data {
    SymmetricKey(size: .init(bitCount: randomLength * 8)).withUnsafeBytes { Data($0) }
  }

  private static func seal(_ message: [String: Any], with key: SymmetricKey) throws -> Data {
    let body = try PropertyListSerialization.data(
      fromPropertyList: message, format: .binary, options: 0)
    return try ChaChaPoly.seal(body, using: key).combined
  }

  /// Nothing is decoded before it is known who wrote it.
  private static func open(_ message: Data, with key: SymmetricKey) throws -> [String: Any] {
    guard let box = try? ChaChaPoly.SealedBox(combined: message),
      let body = try? ChaChaPoly.open(box, using: key),
      let fields = try? PropertyListSerialization.propertyList(
        from: body, options: [], format: nil) as? [String: Any]
    else { throw LocalSocket.Failure.notAuthentic }
    return fields
  }
}
