import UIKit
import Flutter

/// The window and its lifecycle belong to `FlutterSceneDelegate`, named in
/// Info.plist. Apps built with the iOS 27 SDK have to adopt scenes to launch
/// at all.
///
/// Opened URLs and files arrive at the scene too, and Flutter hands them to
/// the plugins from there, so there is no `application(_:open:options:)` here:
/// UIKit no longer calls it.
@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// The engine of the storyboard's `FlutterViewController`. It exists only
  /// once the scene connects, which is after `didFinishLaunching`, so this is
  /// the earliest place for anything that needs it.
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    AutofillIdentityChannel.register(with: messenger)
    SecureWindowChannel.register(with: messenger)
    SignInWindowChannel.register(with: messenger)
    if let registrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "CloudLinkChannel")
    {
      CloudLinkChannel.register(with: registrar)
    }
  }
}
