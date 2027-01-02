import FlutterMacOS

// Kept until the end: an engine that never started waits forever when a view goes away.
let engine = MainWindowEngine(name: "check", project: nil, allowHeadlessExecution: false)
let apollo = FlutterViewController(engine: engine, nibName: nil, bundle: nil)
let isAllowed = engine.allowMoreViews()
let sheet = isAllowed ? FlutterViewController(engine: engine, nibName: nil, bundle: nil) : apollo
guard sheet.viewIdentifier != apollo.viewIdentifier else {
  fatalError("This Flutter can't show the assistant's windows, see FlutterWindowSupport.swift")
}
