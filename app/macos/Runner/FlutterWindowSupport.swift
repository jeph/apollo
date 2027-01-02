import Foundation

// Flutter can draw several windows of one app on the Mac, but keeps it private for now:
// https://github.com/flutter/flutter/issues/145874
enum FlutterWindowSupport {
  static let enableMultiView = NSSelectorFromString("enableMultiView")
  static let updateSemantics = NSSelectorFromString("updateSemantics:")

  // The type covers the fields of `FlutterSemanticsUpdate2`, so that its view id can be read.
  static func isAvailable(engine: AnyClass, controller: AnyClass) -> Bool {
    type(of: enableMultiView, in: engine) == "v16@0:8"
      && type(of: updateSemantics, in: controller) == "v24@0:8r^{?=QQ^^{?}Q^^{?}q}16"
  }

  static func viewIdentifier(ofSemantics update: UnsafeRawPointer) -> Int64 {
    update.load(fromByteOffset: 40, as: Int64.self)
  }

  private static func type(of selector: Selector, in owner: AnyClass) -> String? {
    class_getInstanceMethod(owner, selector).flatMap(method_getTypeEncoding)
      .map(String.init(cString:))
  }
}
