import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    // Room for a sidebar, a list with its columns and a peek panel, and dialogs with long content: 1440x920 (or 90%
    // of a smaller screen), centred; it can't be made smaller than 1120x720, where layouts start to wrap and clip.
    let minimum = NSSize(width: 1120, height: 720)
    let visible = (self.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 920)
    let width = min(1440, max(minimum.width, visible.width * 0.9))
    let height = min(920, max(minimum.height, visible.height * 0.9))
    let frame = NSRect(
      x: visible.midX - width / 2, y: visible.midY - height / 2, width: width, height: height)
    self.setFrame(frame, display: true)
    self.minSize = minimum

    // Content runs under a transparent titlebar: the window buttons float over the sidebar (the Dart side leaves
    // TickityThemeTokens.titlebar of room above it), and the window drags by its background.
    self.styleMask.insert(.fullSizeContentView)
    self.titlebarAppearsTransparent = true
    self.titleVisibility = .hidden
    self.isMovableByWindowBackground = true

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
