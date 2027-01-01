import Cocoa
import FlutterMacOS
import WebKit

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    // The first window's Dart side gets what the app was started with (`--workspace=<folder> --at=<page>`).
    let project = FlutterDartProject()
    project.dartEntrypointArguments = Array(CommandLine.arguments.dropFirst())
    attach(FlutterViewController(project: project), beside: nil)
    FileMenu.shared.install()
    super.awakeFromNib()
  }

  /// The windows opened after the first (File › New Window), kept while they are open.
  private static var others: [MainFlutterWindow] = []

  /// Opens another window: its own Flutter engine, started with [arguments] (the Dart `main` reads them: the
  /// workspace to open and the page to show). It is placed a step down and right of [beside]. The windows share
  /// nothing but the files they read and write.
  static func open(arguments: [String], beside: NSWindow?) {
    let project = FlutterDartProject()
    project.dartEntrypointArguments = arguments
    let window = MainFlutterWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1440, height: 920),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.attach(FlutterViewController(project: project), beside: beside)
    others.append(window)
    var closing: NSObjectProtocol?
    closing = NotificationCenter.default.addObserver(
      forName: NSWindow.willCloseNotification, object: window, queue: .main
    ) { [weak window] _ in
      if let closing { NotificationCenter.default.removeObserver(closing) }
      // Let the close finish, then let go of the window: its Flutter engine stops with it.
      DispatchQueue.main.async {
        window?.contentViewController = nil
        others.removeAll { $0 === window }
      }
    }
    window.makeKeyAndOrderFront(nil)
  }

  /// Asks this window's Dart side to do what the menu bar asked: `newTab`, `closeTab`, `newWindow`.
  func send(command: String) {
    windows?.invokeMethod("command", arguments: command)
  }

  private var windows: FlutterMethodChannel?

  /// Puts [flutterViewController] in the window and sets the window up: its size and place, its look, and the
  /// channels its Dart side calls.
  private func attach(_ flutterViewController: FlutterViewController, beside: NSWindow?) {
    self.contentViewController = flutterViewController

    // Room for a sidebar, a list with its columns and a peek panel, and dialogs with long content: 1440x920 (or 90%
    // of a smaller screen), centred; it can't be made smaller than 1120x720, where layouts start to wrap and clip.
    // Another window takes the size of the one it was opened from, a step down and to the right of it.
    let minimum = NSSize(width: 1120, height: 720)
    let visible = (beside?.screen ?? self.screen ?? NSScreen.main)?.visibleFrame
      ?? NSRect(x: 0, y: 0, width: 1440, height: 920)
    var frame: NSRect
    if let beside {
      frame = beside.frame.offsetBy(dx: 28, dy: -28)
      if frame.maxX > visible.maxX || frame.minY < visible.minY {
        frame.origin = NSPoint(x: visible.minX, y: visible.maxY - frame.height)
      }
    } else {
      let width = min(1440, max(minimum.width, visible.width * 0.9))
      let height = min(920, max(minimum.height, visible.height * 0.9))
      frame = NSRect(x: visible.midX - width / 2, y: visible.midY - height / 2, width: width, height: height)
    }
    self.setFrame(frame, display: true)
    self.minSize = minimum

    // Content runs under a transparent titlebar: the window buttons float over the sidebar (the Dart side leaves
    // TickityThemeTokens.titlebar of room above it), and the window drags by its background.
    self.styleMask.insert(.fullSizeContentView)
    self.titlebarAppearsTransparent = true
    self.titleVisibility = .hidden
    self.isMovableByWindowBackground = true

    // AppKit puts the window buttons back where it likes them whenever it lays the titlebar out (the window is
    // shown, resized, becomes main, leaves full screen): put them back each time, and whenever one is moved.
    for name in [
      NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification,
      NSWindow.didExitFullScreenNotification, NSWindow.didBecomeMainNotification,
      NSWindow.didResignMainNotification, NSWindow.didBecomeKeyNotification,
      NSWindow.didResignKeyNotification, NSWindow.didChangeScreenNotification,
    ] {
      NotificationCenter.default.addObserver(
        self, selector: #selector(placeWindowButtons), name: name, object: self)
    }
    for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
      guard let button = standardWindowButton(kind) else { continue }
      button.postsFrameChangedNotifications = true
      NotificationCenter.default.addObserver(
        self, selector: #selector(placeWindowButtons), name: NSView.frameDidChangeNotification,
        object: button)
    }
    placeWindowButtons()

    RegisterGeneratedPlugins(registry: flutterViewController)

    // The Dart side's `tickify/pasteboard` channel (lib/data/platform.dart): an image on the clipboard, and files
    // dropped on the window from Finder.
    let channel = FlutterMethodChannel(
      name: "tickify/pasteboard", binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "readImage": result(MainFlutterWindow.clipboardPNG())
      default: result(FlutterMethodNotImplemented)
      }
    }
    pasteboard = channel
    registerForDraggedTypes([.fileURL])

    // `tickify/export` (lib/data/platform.dart): a shared page printed to a paginated PDF.
    let export = FlutterMethodChannel(
      name: "tickify/export", binaryMessenger: flutterViewController.engine.binaryMessenger)
    export.setMethodCallHandler { [weak self] call, result in
      guard let self, call.method == "pdf", let args = call.arguments as? [String: Any],
        let html = args["html"] as? String, let path = args["path"] as? String
      else { return result(FlutterMethodNotImplemented) }
      self.printer.print(html: html, to: path, from: self, result: result)
    }

    // `tickify/mermaid` (lib/data/platform.dart): Mermaid diagrams, drawn by the bundled mermaid.js.
    let diagrams = FlutterMethodChannel(
      name: "tickify/mermaid", binaryMessenger: flutterViewController.engine.binaryMessenger)
    diagrams.setMethodCallHandler { [weak self] call, result in
      guard let self, let view = self.contentView else { return result(nil) }
      switch call.method {
      case "load":
        self.mermaid.load(script: call.arguments as? String ?? "", in: view)
        result(nil)
      case "render":
        let args = call.arguments as? [String: Any] ?? [:]
        self.mermaid.render(
          MermaidRenderer.Job(
            code: args["code"] as? String ?? "",
            dark: args["dark"] as? Bool ?? true,
            variables: args["variables"] as? [String: String] ?? [:],
            css: args["css"] as? String ?? "",
            scale: (args["scale"] as? NSNumber)?.doubleValue ?? 1,
            result: result))
      default: result(FlutterMethodNotImplemented)
      }
    }

    // `tickify/window` (lib/data/platform.dart): another window, and closing this one. The menu bar's File items
    // go the other way, as `command`.
    let windows = FlutterMethodChannel(
      name: "tickify/window", binaryMessenger: flutterViewController.engine.binaryMessenger)
    windows.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "new":
        let args = call.arguments as? [String: Any] ?? [:]
        var arguments = ["--new-window"]
        if let workspace = args["workspace"] as? String { arguments.append("--workspace=\(workspace)") }
        if let at = args["at"] as? String { arguments.append("--at=\(at)") }
        MainFlutterWindow.open(arguments: arguments, beside: self)
        result(nil)
      case "close":
        // Answer first: closing the window lets go of the engine the answer travels on.
        result(nil)
        self?.performClose(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
    self.windows = windows
  }

  /// Centres the window buttons in the strip the Dart side leaves along the top (ThemeTokens.titlebar high), a
  /// little in from the corner, so they line up with what sits beside them there: the sidebar's toggle, then back,
  /// forward and search (ThemeTokens.windowButtons is the room they take).
  @objc private func placeWindowButtons() {
    guard !placingWindowButtons, !styleMask.contains(.fullScreen),
      let close = standardWindowButton(.closeButton),
      let mini = standardWindowButton(.miniaturizeButton),
      let zoom = standardWindowButton(.zoomButton),
      let container = close.superview?.superview
    else { return }
    // Moving a button tells this again (it watches their frames): once is enough.
    placingWindowButtons = true
    defer { placingWindowButtons = false }
    let strip: CGFloat = 40
    let left: CGFloat = 14
    // The bar that holds them is as tall as the strip, so its middle is the strip's.
    var bar = container.frame
    bar.size.height = strip
    bar.origin.y = frame.height - strip
    if container.frame != bar { container.frame = bar }
    // How far apart AppKit has them, measured once: later calls can come while it is halfway through moving them.
    // Before AppKit has laid them out they sit on top of each other: that is not a measure to keep (or to use).
    let step = windowButtonStep ?? (mini.frame.minX - close.frame.minX)
    if step <= 0 { return }
    windowButtonStep = step
    for (k, button) in [close, mini, zoom].enumerated() {
      let at = NSPoint(x: left + CGFloat(k) * step, y: (strip - button.frame.height) / 2)
      if button.frame.origin != at { button.setFrameOrigin(at) }
    }
  }

  private var placingWindowButtons = false
  private var windowButtonStep: CGFloat?

  private var pasteboard: FlutterMethodChannel?
  private let mermaid = MermaidRenderer()
  private let printer = PdfPrinter()

  /// The image on the clipboard as PNG (a screenshot, a copied picture), or nil.
  static func clipboardPNG() -> FlutterStandardTypedData? {
    let board = NSPasteboard.general
    if let png = board.data(forType: .png) { return FlutterStandardTypedData(bytes: png) }
    guard let image = NSImage(pasteboard: board), let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:])
    else { return nil }
    return FlutterStandardTypedData(bytes: png)
  }

  private func droppedFiles(_ info: NSDraggingInfo) -> [URL] {
    info.draggingPasteboard.readObjects(
      forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
  }

  @objc func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    droppedFiles(sender).isEmpty ? [] : .copy
  }

  @objc func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
    droppedFiles(sender).isEmpty ? [] : .copy
  }

  /// Sends the dropped files' paths, and where they were dropped (logical pixels from the top left), to Dart.
  @objc func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    let files = droppedFiles(sender)
    guard !files.isEmpty, let content = contentView else { return false }
    let at = content.convert(sender.draggingLocation, from: nil)
    let y = content.isFlipped ? at.y : content.bounds.height - at.y
    pasteboard?.invokeMethod("drop", arguments: ["paths": files.map { $0.path }, "x": at.x, "y": y])
    return true
  }
}

/// Draws Mermaid diagrams: a web view outside the visible area of the window runs the bundled mermaid.js; each diagram
/// comes back as a PNG with its size in points, or as the reason it could not be drawn. One at a time, in order.
final class MermaidRenderer: NSObject, WKNavigationDelegate {
  private var web: WKWebView?
  private var ready = false
  private var busy = false
  private var queue: [Job] = []

  /// One diagram to draw: its source, Mermaid's theme variables and CSS, and how many pixels per point.
  struct Job {
    let code: String
    let dark: Bool
    let variables: [String: String]
    let css: String
    let scale: Double
    let result: FlutterResult
  }

  /// The page that draws: [script] (mermaid.js) goes in as a user script, so nothing in it can end a script tag.
  func load(script: String, in view: NSView) {
    guard web == nil else { return }
    let config = WKWebViewConfiguration()
    config.userContentController.addUserScript(
      WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    let web = WKWebView(frame: NSRect(x: -20000, y: -20000, width: 1600, height: 1200), configuration: config)
    web.setValue(false, forKey: "drawsBackground")
    web.navigationDelegate = self
    view.addSubview(web)
    self.web = web
    web.loadHTMLString(MermaidRenderer.page, baseURL: nil)
  }

  private static let page = """
    <!doctype html><html><head><meta charset="utf-8"><style>
    html, body { margin: 0; padding: 0; background: transparent; }
    #out { display: inline-block; padding: 6px; }
    </style></head><body><div id="out"></div><script>
    let n = 0;
    async function draw(code, dark, variables, css) {
      mermaid.initialize({ startOnLoad: false, securityLevel: 'strict', theme: 'base', darkMode: dark,
        themeVariables: Object.assign({ darkMode: dark }, variables), themeCSS: css,
        fontFamily: variables.fontFamily,
        flowchart: { padding: 14, nodeSpacing: 44, rankSpacing: 52, diagramPadding: 12 },
        sequence: { actorMargin: 56, boxMargin: 12, noteMargin: 12, messageMargin: 40, mirrorActors: false } });
      const out = document.getElementById('out');
      // The card's own color behind it (a snapshot does not keep transparency everywhere).
      document.body.style.background = variables.background || 'transparent';
      try {
        await mermaid.parse(code);
        const { svg } = await mermaid.render('d' + (n++), code);
        out.innerHTML = svg;
        // Mermaid's SVG is width 100% of a box that shrinks to fit it, which the browser resolves to 300 points:
        // give it its own size instead.
        const el = out.querySelector('svg');
        const box = el && el.viewBox && el.viewBox.baseVal;
        if (box && box.width > 0) {
          el.setAttribute('width', box.width);
          el.setAttribute('height', box.height);
          el.style.maxWidth = 'none';
        }
        const r = out.getBoundingClientRect();
        return { w: Math.ceil(r.width), h: Math.ceil(r.height) };
      } catch (e) {
        out.innerHTML = '';
        return { error: String((e && e.message) || e) };
      }
    }
    </script></body></html>
    """

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    ready = true
    next()
  }

  func render(_ job: Job) {
    queue.append(job)
    next()
  }

  private func next() {
    guard ready, !busy, let web, !queue.isEmpty else { return }
    busy = true
    let job = queue.removeFirst()
    web.callAsyncJavaScript(
      "return await draw(code, dark, variables, css)",
      arguments: ["code": job.code, "dark": job.dark, "variables": job.variables, "css": job.css], in: nil,
      in: .page
    ) { [weak self] outcome in
      guard let self else { return }
      guard case .success(let value) = outcome, let drawn = value as? [String: Any] else {
        return self.finish(job.result, ["error": "the diagram could not be drawn"])
      }
      if let error = drawn["error"] as? String { return self.finish(job.result, ["error": error]) }
      let w = (drawn["w"] as? NSNumber)?.doubleValue ?? 0
      let h = (drawn["h"] as? NSNumber)?.doubleValue ?? 0
      guard w > 0, h > 0 else { return self.finish(job.result, ["error": "the diagram is empty"]) }
      web.setFrameSize(NSSize(width: max(w, 16), height: max(h, 16)))
      // A moment to lay out at that size, then the picture.
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
        let shot = WKSnapshotConfiguration()
        shot.rect = NSRect(x: 0, y: 0, width: w, height: h)
        // More pixels for zooming in, but no wider than 8192 (at the screen's own backing scale).
        let backing = web.window?.backingScaleFactor ?? 2
        let scale = max(1, min(job.scale, 8192 / (w * backing)))
        shot.snapshotWidth = NSNumber(value: w * scale)
        web.takeSnapshot(with: shot) { image, _ in
          guard let image, let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
            let png = bitmap.representation(using: .png, properties: [:])
          else { return self.finish(job.result, ["error": "the diagram could not be drawn"]) }
          self.finish(job.result, ["png": FlutterStandardTypedData(bytes: png), "width": w, "height": h])
        }
      }
    }
  }

  private func finish(_ result: FlutterResult, _ value: [String: Any]) {
    result(value)
    busy = false
    next()
  }
}

/// Prints an HTML page to a paginated PDF file: the page is laid out in a web view outside the visible area of the
/// window, then printed to the file with no panels shown. One at a time.
final class PdfPrinter: NSObject, WKNavigationDelegate {
  private var web: WKWebView?
  private var job: (path: String, result: FlutterResult)?
  private weak var window: NSWindow?

  func print(html: String, to path: String, from window: NSWindow, result: @escaping FlutterResult) {
    guard job == nil, let view = window.contentView else {
      return result(FlutterError(code: "busy", message: "another PDF is being made", details: nil))
    }
    let web = WKWebView(frame: NSRect(x: -20000, y: -20000, width: 800, height: 1100))
    web.navigationDelegate = self
    view.addSubview(web)
    self.web = web
    self.window = window
    job = (path, result)
    web.loadHTMLString(html, baseURL: nil)
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    // A moment for images to decode before the page is printed.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.save() }
  }

  private func save() {
    guard let web, let job, let window else { return }
    let info = NSPrintInfo.shared.copy() as! NSPrintInfo
    info.jobDisposition = .save
    info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = URL(fileURLWithPath: job.path)
    info.horizontalPagination = .fit
    info.verticalPagination = .automatic
    info.topMargin = 40
    info.bottomMargin = 40
    info.leftMargin = 40
    info.rightMargin = 40
    let operation = web.printOperation(with: info)
    operation.showsPrintPanel = false
    operation.showsProgressPanel = false
    operation.view?.frame = web.bounds
    operation.runModal(
      for: window, delegate: self, didRun: #selector(printed(_:success:contextInfo:)), contextInfo: nil)
  }

  /// AppKit calls this on the print operation's own thread; WebKit and Flutter must only be touched on the main one.
  @objc private func printed(_ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
    DispatchQueue.main.async { self.finish(success: success) }
  }

  private func finish(success: Bool) {
    guard let job else { return }
    web?.removeFromSuperview()
    web = nil
    self.job = nil
    job.result(success ? nil : FlutterError(code: "print", message: "the PDF could not be saved", details: nil))
  }
}

/// The File menu: New Tab, New Window, Close Tab. Each asks the window in front (its Dart side decides: ⌘W closes
/// the window when it has one tab). Flutter hears these keys first while a window has the keyboard; the menu is how
/// they are found, and what answers when nothing else does.
final class FileMenu: NSObject {
  static let shared = FileMenu()
  private var installed = false

  func install() {
    // The menu bar comes from the same nib as the first window: wait until it is in place.
    DispatchQueue.main.async {
      guard !self.installed, let bar = NSApp.mainMenu else { return }
      self.installed = true
      let menu = NSMenu(title: "File")
      self.add("New Tab", #selector(self.newTab(_:)), "t", [.command], to: menu)
      self.add("New Window", #selector(self.newWindow(_:)), "n", [.command, .shift], to: menu)
      menu.addItem(.separator())
      self.add("Close Tab", #selector(self.closeTab(_:)), "w", [.command], to: menu)
      let item = NSMenuItem(title: "File", action: nil, keyEquivalent: "")
      item.submenu = menu
      bar.insertItem(item, at: min(1, bar.numberOfItems))
    }
  }

  private func add(
    _ title: String, _ action: Selector, _ key: String, _ modifiers: NSEvent.ModifierFlags, to menu: NSMenu
  ) {
    let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
    item.keyEquivalentModifierMask = modifiers
    item.target = self
    menu.addItem(item)
  }

  /// The window the menu acts on: the one with the keyboard, else the one in front.
  private var front: MainFlutterWindow? {
    (NSApp.keyWindow ?? NSApp.mainWindow) as? MainFlutterWindow
      ?? NSApp.orderedWindows.lazy.compactMap { $0 as? MainFlutterWindow }.first { $0.isVisible }
  }

  @objc func newTab(_ sender: Any?) { front?.send(command: "newTab") }

  @objc func closeTab(_ sender: Any?) {
    if let front { front.send(command: "closeTab") } else { NSApp.keyWindow?.performClose(sender) }
  }

  @objc func newWindow(_ sender: Any?) {
    if let front {
      front.send(command: "newWindow")
    } else {
      MainFlutterWindow.open(arguments: ["--new-window"], beside: nil)
    }
  }
}
