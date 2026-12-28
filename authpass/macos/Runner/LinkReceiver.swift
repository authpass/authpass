import Foundation

#if canImport(FlutterMacOS)
  import FlutterMacOS
#endif

/// The links which opened AuthPass, for example at the end of a sign-in in the
/// browser. Such a link contains a code, so never log one.
///
/// A link can also start the app. Flutter drops messages until Dart runs, so
/// links wait here until Dart asks for them.
final class WaitingLinks {
  private var waiting: [URL] = []
  private var deliver: ((URL) -> Void)?

  /// Returns whether nobody else has to look at `urls`.
  func open(_ urls: [URL]) -> Bool {
    let links = urls.filter(Self.isForDart)
    if let deliver {
      links.forEach(deliver)
    } else {
      waiting += links
    }
    return links.count == urls.count
  }

  /// From now on every link goes to `deliver`, first those which waited.
  func start(_ deliver: @escaping (URL) -> Void) {
    self.deliver = deliver
    let links = waiting
    waiting = []
    links.forEach(deliver)
  }

  /// Not files, not the answers for the Google plugin, and not
  /// `authpass://open/…`, which the connection to Chrome handles itself.
  private static func isForDart(_ url: URL) -> Bool {
    url.scheme?.lowercased() == "authpass" && url.host?.lowercased() != "open"
  }
}

#if canImport(FlutterMacOS)
  /// Passes links on to the handlers of `FilePickerState` in Dart.
  ///
  /// The plugin file_picker_writable wants to do that itself, but it never gets
  /// a link: it registers for the Apple Event, which AppKit takes over later
  /// because `FlutterAppDelegate` implements `application(_:open:)`.
  final class LinkReceiver: NSObject, FlutterAppLifecycleDelegate {
    private let links = WaitingLinks()

    static func register(with registrar: FlutterPluginRegistrar) {
      let receiver = LinkReceiver()
      registrar.addApplicationDelegate(receiver)
      let plugin = FlutterMethodChannel(
        name: "design.codeux.file_picker_writable", binaryMessenger: registrar.messenger)
      let channel = FlutterMethodChannel(
        name: "design.codeux.authpass/links", binaryMessenger: registrar.messenger)
      // Dart asks once its handlers are there.
      channel.setMethodCallHandler { call, result in
        guard call.method == "listen" else { return result(FlutterMethodNotImplemented) }
        receiver.links.start { plugin.invokeMethod("handleUri", arguments: $0.absoluteString) }
        result(nil)
      }
    }

    func handleOpen(_ urls: [URL]) -> Bool {
      links.open(urls)
    }
  }
#endif
