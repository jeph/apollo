import Cocoa

extension NSPanel {
  /// Above the Dock, the menu bar and apps in full screen, in every Space. A higher order is above
  /// the other windows that float, whichever was used last.
  func floatTransparently(order: Int) {
    isOpaque = false
    backgroundColor = .clear
    hasShadow = false
    hidesOnDeactivate = false
    canHide = false
    isReleasedWhenClosed = false
    isMovable = false
    animationBehavior = .none
    level = NSWindow.Level(NSWindow.Level.statusBar.rawValue + order)
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
  }
}

/// Shows a Flutter view over other apps. Apollo itself stays in the background, also while this
/// has the keyboard.
final class FloatingPanel: NSPanel {
  private let mayTakeFocus: Bool
  private let catcher: ClickCatcher

  init(size: CGSize, order: Int, shape: ClickableShape, mayTakeFocus: Bool) {
    self.mayTakeFocus = mayTakeFocus
    catcher = ClickCatcher(shape: shape, order: order)
    super.init(
      contentRect: CGRect(origin: .zero, size: size),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    catcher.serve(self)
    floatTransparently(order: order)
    ignoresMouseEvents = true
    catcher.setFrame(frame, display: false)
  }

  override var canBecomeKey: Bool { mayTakeFocus }
  override var canBecomeMain: Bool { false }

  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    super.performKeyEquivalent(with: event.resolvingPasteCommandKey)
  }

  var isHiddenFromPictures: Bool {
    get { sharingType == .none }
    set {
      sharingType = newValue ? .none : .readOnly
      catcher.sharingType = sharingType
    }
  }

  func setShape(_ shape: ClickableShape) {
    catcher.setShape(shape)
  }

  func move(to origin: CGPoint) {
    setFrameOrigin(origin)
  }

  func show() {
    orderFrontRegardless()
    guard catcher.parent == nil else { return }
    catcher.setFrameOrigin(frame.origin)
    addChildWindow(catcher, ordered: .below)
  }

  func hide() {
    catcher.cancelPress()
    removeChildWindow(catcher)
    catcher.orderOut(nil)
    orderOut(nil)
  }

  func takeFocus() {
    show()
    becomeKeyIfAllowed()
  }

  func dispose() {
    hide()
    contentViewController = nil
    close()
    catcher.close()
  }

  func becomeKeyIfAllowed() {
    if mayTakeFocus { makeKey() }
  }
}
