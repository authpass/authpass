import Flutter
import UIKit

/// Hands the link from an email for signing in to AuthPass Cloud to Dart. iOS
/// knows from `Runner.entitlements` that it belongs to AuthPass, and passes it on
/// as an activity, not like a file or a link with the scheme of AuthPass.
final class CloudLinkChannel: NSObject, FlutterSceneLifeCycleDelegate {
  static let channelName = "design.codeux.authpass/cloud_link"

  private static let host = "in.authpass.app"

  /// Flutter doesn't keep it.
  private static var shared: CloudLinkChannel?

  private let channel: FlutterMethodChannel

  /// Whether Dart takes links already.
  private var isListening = false

  /// What started AuthPass, until Dart asks for it.
  private var pending: String?

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = CloudLinkChannel(messenger: registrar.messenger())
    shared = instance
    registrar.addSceneDelegate(instance)
  }

  private init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: CloudLinkChannel.channelName, binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, call.method == "listen" else {
        result(FlutterMethodNotImplemented)
        return
      }
      isListening = true
      result(pending)
      pending = nil
    }
  }

  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    connectionOptions?.userActivities.contains(where: open) ?? false
  }

  func scene(_ scene: UIScene, continue userActivity: NSUserActivity) -> Bool {
    open(userActivity)
  }

  /// Returns whether it was such a link. It contains a code, so never log it.
  private func open(_ activity: NSUserActivity) -> Bool {
    guard activity.activityType == NSUserActivityTypeBrowsingWeb,
      let link = activity.webpageURL, link.host == CloudLinkChannel.host
    else {
      return false
    }
    if isListening {
      channel.invokeMethod("open", arguments: link.absoluteString)
    } else {
      pending = link.absoluteString
    }
    return true
  }
}
