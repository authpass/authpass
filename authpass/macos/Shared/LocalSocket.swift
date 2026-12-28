import Foundation

/// A Unix socket in the app group folder. A message is its length in four bytes
/// and then that many bytes. Every program of the user can reach the socket, so
/// only `SecureConversation` may use it.
///
/// Every call blocks. Never use it on the main thread.
struct LocalSocket {
  /// Short, because the whole path has to fit into 103 bytes.
  static let name = "app.sock"
  /// More than the ids of a thousand passkeys the website already knows.
  static let limit = 1 << 20

  enum Failure: Error {
    case pathTooLong
    /// Nobody listens.
    case notConnected
    case broken
    /// Not written by the other one of our two programs, or not just now.
    case notAuthentic
  }

  let descriptor: Int32
  /// For everything on this connection. A slow writer cannot extend it.
  private var deadline = DispatchTime.distantFuture

  init(descriptor: Int32) {
    self.descriptor = descriptor
  }

  func close() {
    Darwin.close(descriptor)
  }

  /// Starts again with every call.
  mutating func setTimeout(_ seconds: Int) {
    deadline = .now() + .seconds(seconds)
  }

  /// Before each read and write, with the time that is left.
  private func applyDeadline(_ option: Int32) throws {
    guard deadline != .distantFuture else { return }
    let now = DispatchTime.now()
    guard now < deadline else { throw Failure.broken }
    let left = max((deadline.uptimeNanoseconds - now.uptimeNanoseconds) / 1000, 1000)
    var time = timeval(tv_sec: Int(left / 1_000_000), tv_usec: Int32(left % 1_000_000))
    setsockopt(descriptor, SOL_SOCKET, option, &time, socklen_t(MemoryLayout<timeval>.size))
  }

  /// A write to a closed connection must fail instead of ending the process.
  func ignoreSignal() {
    var on: Int32 = 1
    setsockopt(
      descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
  }

  // MARK: - connecting

  static func create() throws -> LocalSocket {
    let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
    guard descriptor >= 0 else { throw Failure.broken }
    _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
    let socket = LocalSocket(descriptor: descriptor)
    socket.ignoreSignal()
    return socket
  }

  static func connect(to path: String) throws -> LocalSocket {
    let socket = try create()
    do {
      let result = try withAddress(path) { Darwin.connect(socket.descriptor, $0, $1) }
      guard result == 0 else { throw Failure.notConnected }
      return socket
    } catch {
      socket.close()
      throw error
    }
  }

  static func listen(at path: String) throws -> LocalSocket {
    let socket = try create()
    do {
      // Left behind by the last run. Only the holder of the lock gets here.
      unlink(path)
      let result = try withAddress(path) { Darwin.bind(socket.descriptor, $0, $1) }
      guard result == 0, lchmod(path, 0o600) == 0, Darwin.listen(socket.descriptor, 8) == 0
      else { throw Failure.broken }
      return socket
    } catch {
      socket.close()
      throw error
    }
  }

  private static func withAddress(
    _ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32
  ) throws -> Int32 {
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8)
    guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
      throw Failure.pathTooLong
    }
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
    return withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        body($0, socklen_t(MemoryLayout<sockaddr_un>.size))
      }
    }
  }

  // MARK: - messages

  func send(_ body: Data) throws {
    guard body.count <= Self.limit else { throw Failure.broken }
    let length = withUnsafeBytes(of: UInt32(body.count).bigEndian) { Data($0) }
    let whole = length + body
    try whole.withUnsafeBytes { buffer in
      var sent = 0
      while sent < buffer.count {
        try applyDeadline(SO_SNDTIMEO)
        let count = write(descriptor, buffer.baseAddress! + sent, buffer.count - sent)
        if count < 0, errno == EINTR { continue }
        guard count > 0 else { throw Failure.broken }
        sent += count
      }
    }
  }

  func receive() throws -> Data {
    let length = try read(4).reduce(0) { $0 << 8 | Int($1) }
    guard length > 0, length <= Self.limit else { throw Failure.broken }
    return try read(length)
  }

  private func read(_ count: Int) throws -> Data {
    var data = Data(count: count)
    try data.withUnsafeMutableBytes { buffer in
      var received = 0
      while received < count {
        try applyDeadline(SO_RCVTIMEO)
        let size = Darwin.read(descriptor, buffer.baseAddress! + received, count - received)
        if size < 0, errno == EINTR { continue }
        guard size > 0 else { throw Failure.broken }
        received += size
      }
    }
    return data
  }
}
