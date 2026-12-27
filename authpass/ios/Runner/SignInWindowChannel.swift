import AuthenticationServices
import Flutter
import UIKit

/// Shows a sign-in page in the window iOS has for that.
///
/// It has the sign-ins of Safari. iOS hands the link at the end only to the app
/// which opened the window, even if another one has the same scheme.
enum SignInWindowChannel {
  static let channelName = "design.codeux.authpass/sign_in_window"

  private static let presenter = Presenter()

  /// Has to be kept for as long as the window is open.
  private static var session: ASWebAuthenticationSession?

  /// Answers the call which opened the window. Nil if it already has an answer.
  private static var pending: FlutterResult?

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "open":
        guard let arguments = call.arguments as? [String: String],
          let page = arguments["page"].flatMap(URL.init(string:)),
          let scheme = arguments["scheme"]
        else {
          result(
            FlutterError(
              code: "invalid_argument",
              message: "open expects a page and a scheme",
              details: nil))
          return
        }
        open(page, scheme: scheme, result: result)
      case "close":
        close()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// Answers with the link at the end, or with nil if the user closed the
  /// window. Errors don't mention addresses, which can contain a sign-in code.
  private static func open(
    _ page: URL, scheme: String, result: @escaping FlutterResult
  ) {
    close()
    // Weak, because the session keeps the closure below.
    weak var opened: ASWebAuthenticationSession?
    let next = ASWebAuthenticationSession(
      url: page, callbackURLScheme: scheme
    ) { link, error in
      // A window which was closed from here already has its answer.
      guard let opened = opened, opened === session else {
        return
      }
      if let link = link {
        finish(link.absoluteString)
      } else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin {
        finish(nil)
      } else {
        finish(failure)
      }
    }
    opened = next
    next.presentationContextProvider = presenter
    session = next
    pending = result
    // It may report the error to the closure above as well.
    if !next.start(), next === session {
      finish(failure)
    }
  }

  private static var failure: FlutterError {
    FlutterError(
      code: "failed", message: "The window did not open", details: nil)
  }

  private static func close() {
    let open = session
    finish(nil)
    // iOS doesn't say whether this calls the closure.
    open?.cancel()
  }

  private static func finish(_ answer: Any?) {
    let result = pending
    pending = nil
    session = nil
    result?(answer)
  }

  private class Presenter: NSObject,
    ASWebAuthenticationPresentationContextProviding
  {
    func presentationAnchor(
      for session: ASWebAuthenticationSession
    ) -> ASPresentationAnchor {
      let windows = UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap { $0.windows }
      return windows.first { $0.isKeyWindow } ?? windows.first ?? UIWindow()
    }
  }
}
