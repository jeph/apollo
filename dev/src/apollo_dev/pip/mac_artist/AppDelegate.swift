import Cocoa
import FlutterMacOS
import Metal

@main
class AppDelegate: FlutterAppDelegate {
  private var engine: FlutterEngine?

  override func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.prohibited)
    saveExactly(side: sideOfPictures())
    let project = FlutterDartProject()
    project.dartEntrypointArguments = Array(CommandLine.arguments.dropFirst())
    let engine = FlutterEngine(name: "artist", project: project, allowHeadlessExecution: true)
    self.engine = engine
    if !engine.run(withEntrypoint: nil) { exit(1) }
  }

  private func sideOfPictures() -> Int {
    let frames = URL(fileURLWithPath: CommandLine.arguments[1])
    guard let data = try? Data(contentsOf: frames.appendingPathComponent("frames.json")),
      let list = try? JSONDecoder().decode(FrameList.self, from: data)
    else { exit(1) }
    return list.side
  }

  /// Flutter compresses a picture this app saves, which is off by up to 16 of 255. The app's
  /// windows aren't compressed. Smaller ones stay as they are, because Pip's hats are kept in them.
  private func saveExactly(side: Int) {
    let name = NSSelectorFromString("newTextureWithDescriptor:")
    guard let device = MTLCreateSystemDefaultDevice(),
      let method = class_getInstanceMethod(object_getClass(device), name)
    else { exit(1) }
    let original = unsafeBitCast(method_getImplementation(method), to: MakeTexture.self)
    let make: @convention(block) (AnyObject, MTLTextureDescriptor) -> Unmanaged<AnyObject>? = {
      if #available(macOS 12.5, *), $1.width == side, $1.height == side {
        $1.compressionType = .lossless
      }
      return original($0, name, $1)
    }
    method_setImplementation(method, imp_implementationWithBlock(make))
  }
}

private struct FrameList: Decodable {
  let side: Int
}

private typealias MakeTexture =
  @convention(c) (AnyObject, Selector, MTLTextureDescriptor) -> Unmanaged<AnyObject>?
