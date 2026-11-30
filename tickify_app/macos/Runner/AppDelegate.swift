import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  /// Quit at once. Flutter's own answer asks one window's engine whether the app may quit, and each window has its
  /// own (File › New Window): once that window is closed, nothing answers and the app would never quit. Nothing here
  /// waits on quitting: every edit is written when it is made.
  override func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    return .terminateNow
  }
}
