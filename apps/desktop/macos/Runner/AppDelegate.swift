import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  // A menu bar app: hiding the window at login (or into the menu bar)
  // leaves no window, and AppKit then quit the app on the spot, past the
  // Dart quit path (CI e2e). Quitting is the Dart side's decision: closing
  // the window goes through it and ends with NSApp.terminate.
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  // Click on the Dock icon with the window hidden in the menu bar: AppKit
  // brings back only minimized windows, not hidden ones, so the click did
  // nothing. Show the main window again.
  override func applicationShouldHandleReopen(
    _ sender: NSApplication, hasVisibleWindows flag: Bool
  ) -> Bool {
    if !flag, let window = mainFlutterWindow {
      window.makeKeyAndOrderFront(nil)
      sender.activate(ignoringOtherApps: true)
    }
    return true
  }
}
