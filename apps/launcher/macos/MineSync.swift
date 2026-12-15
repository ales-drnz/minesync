// macOS: the main executable of MineSync.app (Contents/MacOS/MineSync).
// A small AppKit program, because LaunchServices treats the process it
// started as the app for as long as it lives: opening MineSync.app again
// from the Finder, Launchpad or Spotlight starts nothing, it sends that
// process a "reopen" Apple event. The Dart launcher cannot read Apple
// events, and a launcher that detached from LaunchServices was still
// counted as the app (CI e2e, macOS 26): the second open did nothing.
//
// So this stub stays the process LaunchServices knows. It runs the Dart
// launcher (minesync-launcher, next to it) with the same arguments and
// stdio, and exits with its exit code. On a reopen it starts one more
// launcher, which finds the first one supervising and asks the running app
// to show its window, as a second start does on Linux and Windows. Updates,
// trials, rollbacks and the restart with exit code 75 all stay in the Dart
// launcher.
//
// Built by tools/package/macos/app.sh with swiftc -parse-as-library; no
// Xcode project.
import AppKit

let launcherName = "minesync-launcher"

let stubPath = Bundle.main.executablePath ?? CommandLine.arguments[0]
let launcherPath = (stubPath as NSString).deletingLastPathComponent + "/" + launcherName

// Old systems pass the process serial number as an argument: not ours.
let arguments = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("-psn_") }

/// The exit code a shell would report for [p].
func exitCode(_ p: Process) -> Int32 {
  p.terminationReason == .uncaughtSignal ? 128 + p.terminationStatus : p.terminationStatus
}

func startLauncher(_ args: [String]) throws -> Process {
  let p = Process()
  p.executableURL = URL(fileURLWithPath: launcherPath)
  p.arguments = args
  var env = ProcessInfo.processInfo.environment
  // The command the app registers for the start at login: this stub, so
  // that a login start is the app LaunchServices knows too.
  env["MINESYNC_APP_STUB"] = stubPath
  p.environment = env
  // stdin, stdout and stderr are inherited: the launcher looks at them to
  // tell a start from the Finder (/dev/null) from one in a terminal.
  try p.run()
  return p
}

@MainActor
final class Stub: NSObject, NSApplicationDelegate {
  private var main: Process?
  private var reopened: Process?

  func applicationWillFinishLaunching(_ notification: Notification) {
    // Handled here rather than through applicationShouldHandleReopen: the
    // stub has no Dock icon and no window (LSUIElement), and the event must
    // reach this code whatever AppKit makes of such an app.
    NSAppleEventManager.shared().setEventHandler(
      self,
      andSelector: #selector(reopen(_:withReply:)),
      forEventClass: AEEventClass(kCoreEventClass),
      andEventID: AEEventID(kAEReopenApplication))
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    do {
      let p = try startLauncher(Array(arguments))
      p.terminationHandler = { p in
        let code = exitCode(p)
        DispatchQueue.main.async { exit(code) }
      }
      main = p
    } catch {
      fail("\(error)")
    }
  }

  @objc func reopen(_ event: NSAppleEventDescriptor, withReply reply: NSAppleEventDescriptor) {
    // A double click sends more than one: one launcher at a time.
    if let r = reopened, r.isRunning { return }
    // The click gave this process the right to bring a window to the front:
    // pass it on to the app, which is about to show itself.
    if #available(macOS 14.0, *),
      let id = Bundle.main.object(forInfoDictionaryKey: "MineSyncAppIdentifier") as? String
    {
      NSApp.yieldActivation(toApplicationWithBundleIdentifier: id)
    }
    reopened = try? startLauncher([])
  }

  // Logout, shutdown, "Quit" from Activity Monitor: the stub goes at once.
  // The launcher and the app get their own request and quit their own way.
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    .terminateNow
  }

  /// The launcher cannot even start: a broken or incomplete MineSync.app.
  private func fail(_ detail: String) -> Never {
    let it = Locale.preferredLanguages.first?.hasPrefix("it") ?? false
    let alert = NSAlert()
    alert.alertStyle = .critical
    alert.messageText = "MineSync"
    alert.informativeText =
      it
      ? "MineSync non è riuscito ad avviarsi (\(detail)).\n\nReinstallalo dal sito."
      : "MineSync could not start (\(detail)).\n\nReinstall it from the website."
    NSApp.activate(ignoringOtherApps: true)
    alert.runModal()
    exit(70)
  }
}

@main
enum Main {
  @MainActor
  static func main() {
    // No AppKit for a question asked from a script (tools/package/verify.sh).
    if arguments.contains("--selftest") {
      do {
        let p = try startLauncher(arguments)
        p.waitUntilExit()
        exit(exitCode(p))
      } catch {
        FileHandle.standardError.write("\(launcherPath): \(error)\n".data(using: .utf8)!)
        exit(70)
      }
    }
    let app = NSApplication.shared
    let delegate = Stub()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    // the application keeps its delegate only weakly
    withExtendedLifetime(delegate) { app.run() }
  }
}
