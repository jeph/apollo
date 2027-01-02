import Cocoa
import FlutterMacOS

/// A video draws in step with the view of Apollo's own window, and stands still while that window is
/// closed. This gives it the view in use instead.
@MainActor
final class WindowPlugins: NSObject, @preconcurrency FlutterPluginRegistry {
  private let registry: FlutterPluginRegistry
  /// The plugin doesn't hold on to it.
  private var videos: ViewInUseRegistrar?

  init(_ registry: FlutterPluginRegistry) {
    self.registry = registry
  }

  func registrar(forPlugin key: String) -> FlutterPluginRegistrar {
    let registrar = registry.registrar(forPlugin: key)
    guard key == "VideoPlayerPlugin" else { return registrar }
    let videos = ViewInUseRegistrar(registrar)
    self.videos = videos
    return videos
  }

  func valuePublished(byPlugin key: String) -> NSObject? {
    registry.valuePublished(byPlugin: key)
  }
}

@MainActor
private final class ViewInUseRegistrar: NSObject, @preconcurrency FlutterPluginRegistrar {
  private let registrar: FlutterPluginRegistrar

  init(_ registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
  }

  /// Without one, the plugin follows the display.
  var viewController: NSViewController? {
    [NSApp.keyWindow, registrar.view?.window]
      .first { $0?.isVisible == true && $0?.contentViewController is FlutterViewController }??
      .contentViewController
  }
  var view: NSView? { viewController?.view }

  var engineIdentifier: Int64 { registrar.engineIdentifier }
  var messenger: FlutterBinaryMessenger { registrar.messenger }
  var textures: FlutterTextureRegistry { registrar.textures }

  func addMethodCallDelegate(_ delegate: FlutterPlugin, channel: FlutterMethodChannel) {
    registrar.addMethodCallDelegate(delegate, channel: channel)
  }
  func addApplicationDelegate(_ delegate: FlutterAppLifecycleDelegate) {
    registrar.addApplicationDelegate(delegate)
  }
  func register(_ factory: FlutterPlatformViewFactory, withId identifier: String) {
    registrar.register(factory, withId: identifier)
  }
  func publish(_ value: NSObject) { registrar.publish(value) }
  func valuePublished(byPlugin key: String) -> NSObject? { registrar.valuePublished(byPlugin: key) }
  func lookupKey(forAsset asset: String) -> String { registrar.lookupKey(forAsset: asset) }
  func lookupKey(forAsset asset: String, fromPackage package: String) -> String {
    registrar.lookupKey(forAsset: asset, fromPackage: package)
  }
}
