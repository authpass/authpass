import Foundation

/// Reads what the app leaves in the app group folder. The app writes, see
/// lib/autofill/autofill_mirror.dart. The extension never does.
@MainActor
final class AutofillFiles: SharedFiles {
  static let manifestName = "autofill_manifest.json"
  static let lockMarkerName = "autofill_lock"
  static let settingsName = "autofill_settings.json"
  static let switchedOnName = "autofill_switched_on"

  /// The choices the app offers, in seconds. Anything else asks every time.
  static let reuseChoices = [0, 30, 60, 300]
  static let defaultReuse = 60

  private let folder: URL

  init(folder: URL) {
    self.folder = folder
  }

  /// The group this build was signed for. Development builds have their own.
  static var appGroup: String? {
    Bundle.main.object(forInfoDictionaryKey: "AuthPassAppGroup") as? String
  }

  static func shared() throws -> AutofillFiles {
    AutofillFiles(folder: try sharedFolder())
  }

  static func sharedFolder() throws -> URL {
    guard let group = appGroup,
      let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    else { throw AutofillProblem.failed }
    return folder
  }

  func state() throws -> SharedState {
    // The marker first: a lock between the two reads must not go unnoticed.
    // With its date, which the app can still change when the disk is full.
    let lockMarker = try read(Self.lockMarkerName).map { content in
      let path = folder.appendingPathComponent(Self.lockMarkerName).path
      let date = try FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date
      return content + Data("\(date?.timeIntervalSince1970 ?? 0)".utf8)
    }
    guard let data = try read(Self.manifestName) else {
      return SharedState(vaults: [], lockMarker: lockMarker)
    }
    let manifest = try JSONDecoder().decode(Manifest.self, from: data)
    guard manifest.version == 1 else { throw AutofillProblem.failed }
    return SharedState(vaults: manifest.entries, lockMarker: lockMarker)
  }

  func isPrepared() -> Bool {
    FileManager.default.fileExists(
      atPath: folder.appendingPathComponent(Self.switchedOnName).path)
  }

  func reuse() -> Duration {
    let seconds: Int
    do {
      seconds = try read(Self.settingsName)
        .map { try JSONDecoder().decode(Settings.self, from: $0).reuseSeconds } ?? Self.defaultReuse
    } catch {
      return .zero
    }
    return Self.reuseChoices.contains(seconds) ? .seconds(seconds) : .zero
  }

  func path(of vault: SharedVault) throws -> String {
    guard !vault.fileName.split(separator: "/").contains("..") else { throw AutofillProblem.failed }
    return folder.appendingPathComponent(vault.fileName).path
  }

  /// The app replaces its files by renaming, which changes the folder.
  func watch(_ changed: @escaping @MainActor () -> Void) -> () -> Void {
    let descriptor = open(folder.path, O_EVTONLY)
    // Without it a change is still noticed before the next fill.
    guard descriptor >= 0 else { return {} }
    let source = DispatchSource.makeFileSystemObjectSource(
      fileDescriptor: descriptor, eventMask: [.write, .delete, .rename], queue: .main)
    source.setEventHandler { MainActor.assumeIsolated { changed() } }
    source.setCancelHandler { close(descriptor) }
    source.resume()
    return { source.cancel() }
  }

  /// Nil if there is no such file. Every other error is one.
  private func read(_ name: String) throws -> Data? {
    do {
      return try Data(contentsOf: folder.appendingPathComponent(name))
    } catch CocoaError.fileReadNoSuchFile {
      return nil
    }
  }

  private struct Manifest: Decodable {
    let version: Int
    let entries: [SharedVault]
  }

  private struct Settings: Decodable {
    let reuseSeconds: Int
  }
}
