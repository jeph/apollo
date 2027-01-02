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
  private var clickMonitors: [Any] = []
  private var dragsBeforePress: Int?
  private var dialogHost: DialogHost?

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
    setHasDialog(false)
    catcher.cancelPress()
    removeChildWindow(catcher)
    catcher.orderOut(nil)
    orderOut(nil)
  }

  /// macOS tells about clicks in other apps without a permission.
  func onOutsideClick(_ clicked: @escaping @MainActor () -> Void) {
    let buttons: NSEvent.EventTypeMask = [
      .leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown,
    ]
    let others = NSEvent.addGlobalMonitorForEvents(matching: buttons) { [weak self] event in
      if self?.endsClick(event) == true { clicked() }
    }
    let own = NSEvent.addLocalMonitorForEvents(matching: buttons) { [weak self] event in
      if event.window is MainFlutterWindow, self?.endsClick(event) == true { clicked() }
      return event
    }
    clickMonitors = [others, own].compactMap(\.self)
  }

  /// Whoever drags something may be about to drop it here. And the second click of a double click
  /// may miss Pip, who flies off after the first one.
  private func endsClick(_ event: NSEvent) -> Bool {
    let drags = NSPasteboard(name: .drag).changeCount
    switch event.type {
    case .leftMouseDown:
      dragsBeforePress = drags
      return false
    case .leftMouseUp:
      defer { dragsBeforePress = nil }
      return isVisible && dragsBeforePress == drags && event.clickCount < 2
    default:
      return isVisible
    }
  }

  func takeFiles(_ dragged: @escaping (FileDrag) -> Void) {
    catcher.takeFiles(dragged)
  }

  /// A dialog opens in front of the window with the keyboard and grays it out.
  func setHasDialog(_ hasDialog: Bool) {
    if hasDialog, isKeyWindow {
      dialogHost = DialogHost(over: self)
    } else if let dialogHost, !hasDialog {
      self.dialogHost = nil
      let hadFocus = dialogHost.isKeyWindow
      dialogHost.dispose()
      if hadFocus, isVisible { makeKey() }
    }
  }

  func takeFocus() {
    show()
    becomeKeyIfAllowed()
  }

  func dispose() {
    clickMonitors.forEach(NSEvent.removeMonitor)
    clickMonitors = []
    hide()
    contentViewController = nil
    close()
    catcher.close()
  }

  func becomeKeyIfAllowed() {
    if mayTakeFocus { makeKey() }
  }
}

/// Too small to see, so that nothing looks gray behind a dialog.
private final class DialogHost: NSPanel {
  init(over panel: FloatingPanel) {
    let screen = (panel.screen ?? .main)?.visibleFrame ?? panel.frame
    let top = CGPoint(x: panel.frame.midX, y: screen.minY + screen.height * 0.85)
    super.init(
      contentRect: CGRect(origin: top, size: CGSize(width: 1, height: 1)),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    floatTransparently(order: 0)
    level = NSWindow.Level(panel.level.rawValue + 1)
    makeKeyAndOrderFront(nil)
  }

  override var canBecomeKey: Bool { true }

  func dispose() {
    if let attachedSheet { endSheet(attachedSheet, returnCode: .cancel) }
    close()
  }
}
