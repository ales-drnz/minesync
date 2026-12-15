# 0.1.8: lifecycle review and checks on real machines

What changed in 0.1.8 around starting, updating, closing and reopening the
app, how each case should look to the user, and what only a real Windows PC
or Mac can confirm. Everything here passed headless tests on Linux; nothing
below has run on Windows or macOS outside CI.

How to read the logs while testing:

| | Launcher | App |
|---|---|---|
| Windows | `%LOCALAPPDATA%\MineSync\launcher.log` | `%LOCALAPPDATA%\MineSync\logs\app.log` |
| macOS | `~/Library/Application Support/MineSync/launcher.log` | `~/Library/Logs/MineSync/app.log` |
| Linux | next to the launcher, or `~/.local/share/MineSync/launcher.log` (AppImage) | `~/.local/state/minesync/logs/app.log` |

## Lifecycle, case by case

### First start
- **Windows.** The installer is not signed: SmartScreen shows "Windows
  protected your PC" → «More info» → «Run anyway». The installer starts the
  app at the end; the window must come to the front.
- **macOS.** The app is ad-hoc signed, not notarized. On macOS 15 a
  double-click shows "MineSync can't be opened"; the user has to go to
  System Settings › Privacy & Security › «Open Anyway». The download page
  should say so (not done: website text).
  - If the user opens MineSync.app from Downloads or straight from the dmg
    without moving it, Gatekeeper runs it from a random read-only copy
    (App Translocation). It works, but «Start with the system» now
    registers `/Applications/MineSync.app` (or `~/Applications`) when that
    exists, never the temporary path.
  - The starting version copied to Application Support no longer carries
    the quarantine flag.

### Update
- Two-phase trial: the new version writes `run/started-<v>` as soon as its
  code runs, then `run/healthy-<v>` after the first frame. The launcher
  waits 180 s for the first, then 60 s for the second. A timeout is one
  attempt out of two; only then is the version marked bad and the previous
  one started.
- Windows: the launcher passes the foreground right to the app it starts,
  so the restarted window comes to the front.
- The launcher replaces itself (Windows only) transactionally: if the new
  exe cannot be moved into place the old one is put back.
- macOS: MineSync.app's main executable is a small native stub that runs
  the launcher and answers a second open from the Finder; the launcher
  still restarts the app on exit 75.

### Closing
- «Quit» in the system tray, Alt+F4, the window's close button and now
  **Cmd+Q, Quit in the Dock menu and logout on macOS** all go through the
  same path: with a session running, the confirmation and the final upload.
- The tray icon counts as available only if the system really shows it.
  Without it, closing the window minimizes instead of hiding: the app can
  no longer vanish into a tray that does not exist (Windows: taskbar not
  there, icon not loaded or not added; Linux: no StatusNotifier host).

### Reopening
- Windows: a second start (Start menu, desktop shortcut) asks the running
  app to show itself and lets it take the foreground.
- macOS: reopening MineSync.app from the Finder, Launchpad or Spotlight
  starts a new launcher that asks the running app to show itself; a click
  on the Dock icon shows a window hidden in the menu bar.
- The window comes back where it was; if that monitor is gone it starts in
  the center, and if it was larger than the current screen it is fitted.

### Crash
- App crash during a session: the guard stops the server; the next start
  says the previous run did not close cleanly and offers to resume the
  session (yellow «Play»).
- Nothing startable (version folder deleted, exe blocked): Windows and
  macOS show a native error dialog pointing to `launcher.log`, instead of
  nothing at all.

### Suspend
- During a session, a suspend longer than 90 s lets the lock expire on the
  hub (friends' Telegram says the client stopped responding). The lock is
  not taken away: on resume the heartbeat renews it and the session goes
  on. Only if a friend forced the takeover meanwhile does the session stop
  and says the lock was lost.

## Checks that run in CI

Since the `e2e` job (`tools/e2e`, see its README), CI checks part of the
list below on every push to main. It runs the built packages on
windows-latest, macos-latest and Ubuntu with Xvfb. The items marked
**(CI)** are covered there; on a real machine they only need a second look
if CI cannot reproduce something.

| Check | Windows | macOS | Linux |
|---|---|---|---|
| First start from the package; window shown and on screen | ✔ | ✔ | ✔ (no window probe) |
| Quarantine not carried into `versions/` | | ✔ | |
| Second start shows the hidden window, one app process | ✔ | ✔ (Finder `open`) | ✔ |
| Update tried, started, confirmed, `PROMOTED` | ✔ | ✔ | ✔ |
| Update that cannot start: two attempts, `ROLLBACK`, marked bad | ✔ | ✔ | ✔ |
| Nothing to start: native error dialog | ✔ | ✔ | log only |
| Installer over a running app, no `state.lock busy` | ✔ | | |
| Launcher self-update, `.old` removed at the next start | ✔ | | |
| Start at login: window kept in the tray / menu bar | ✔ | ✔ | |
| No taskbar: `tray unavailable`, window stays visible | ✔ | | |
| Window saved off screen opens on a screen | ✔ | ✔ | |
| Close button / Cmd+Q quits, exit 0 | ✔ | ✔ | |

CI cannot cover:

- Gatekeeper and SmartScreen at the first open;
- App Translocation;
- suspend, reboot and logout;
- a real second monitor;
- a session running while quitting, which needs a hub and a Minecraft
  server;
- how the tray or menu bar icon looks (CI saves screenshots for that);
- whether the window really gets the foreground, which a runner with no
  user does not decide like a desktop (CI only notes it).

## Checks that need a real machine

Tick each one; for a failure, «Settings › Info › Logs › Export bundle»
and the time it happened are enough.

### Windows 10/11

1. [ ] **Slow update start.** With Defender on, install 0.1.7, update to
   0.1.8. `launcher.log` shows `trying 0.1.8`, `0.1.8 started, waiting for
   the first frame`, `PROMOTED 0.1.8`, and never `TIMEOUT`.
   - Optional, to force a timeout: set the environment variable
     `MINESYNC_START_TIMEOUT_S=1` before an update. Expected: two
     `TIMEOUT … attempt` lines, then `ROLLBACK`, and the old version
     starts.
2. [ ] **Window in front.** Hide the window in the tray, click another app,
   open MineSync from the Start menu. The window must come to the front,
   not just flash in the taskbar. Same after «Restart now» for an update.
3. [ ] **Quit from the tray with a session.** Confirmation dialog shown,
   final upload done, app gone; reopening works at the first try.
4. [ ] **(CI)** **Launcher self-update.** After an update that changes the launcher,
   `launcher.log` says `launcher updated`. `MineSync.exe.old` disappears at
   the next start.
5. [ ] **(CI)** **Installer over an open app.** Run the new installer with MineSync
   open. It closes the app, installs, and restarts it. `state.json` names
   the new version. With `/LOG`, the setup log has no `state.lock busy`
   line.
6. [ ] **Tray at login.** Enable «Start with the system» and reboot. The
   icon is in the tray and closing the window hides it there. Kill
   `explorer.exe` and start it again: the icon comes back.
7. [ ] **(CI)** **No tray.** Hard to provoke. If `app.log` ever says `tray
   unavailable, falling back`, closing the window must minimize it.
8. [ ] **(CI)** **Nothing to start.** Rename `%LOCALAPPDATA%\MineSync\versions` and
   start MineSync. An error dialog names `launcher.log`. Rename the folder
   back afterwards.
9. [ ] **Suspend during a session.** Suspend for 3 minutes, then resume.
   The session goes on and the next autosave reaches the hub.
10. [ ] **Multiple screens.** Move the window to a second monitor and quit.
    Unplug that monitor, then start. The window appears on the remaining
    screen, fully visible.

### macOS 13+ (Apple Silicon and Intel if possible)

1. [ ] **First open from the dmg.** Go through Gatekeeper's «Open Anyway».
   Then:
   - [ ] the app starts after that;
   - [ ] `xattr -l ~/Library/Application\ Support/MineSync/versions/*/MineSync.app`
     shows no `com.apple.quarantine`.
2. [ ] **Translocation.** Start MineSync from Downloads, without moving it
   into Applications. Turn on «Start with the system».
   - Open `~/Library/LaunchAgents/io.github.alesdrnz.minesync.plist`. If
     `/Applications/MineSync.app` exists it must point there, never to
     `/private/var/folders/…/AppTranslocation/…`.
3. [ ] **(CI)** **Reopen from the Finder.** Hide the window in the menu bar, then
   double-click MineSync.app in Applications. The window comes back.
   - `launcher.log` shows a second launcher saying `already running`.
   - The second open reaches the stub `MineSync.app/Contents/MacOS/MineSync`
     as a reopen event (LaunchServices counts the app as running while the
     stub lives); the stub starts that second launcher. Before the stub
     the launcher detached itself, LaunchServices still counted it as the
     app, and the open did nothing (CI e2e, macOS 26).
4. [ ] **(CI)** **Dock.** With the window hidden, click the Dock icon. The window
   comes back.
5. [ ] **Cmd+Q.**
   - [ ] With a session running: confirmation dialog, final upload, then
     the app quits.
   - [ ] Without a session: it quits at once, with a single Cmd+Q.
   - [ ] Quit from the Dock menu: same behaviour.
6. [ ] **Logout and shutdown with MineSync open.** Note whether macOS says
   MineSync interrupted the logout.
   - Flutter apps always answer "cancel" first and quit right after, so
     the logout may need repeating. If that happens, it predates 0.1.8.
7. [ ] **Update restart.** «Restart now» after an update starts the new
   version. `launcher.log` shows `the app asks for a restart` and
   `PROMOTED`.
8. [ ] **Menu bar icon.** Check it in light and dark mode. It is a colour
   icon, not a template one, so it does not adapt to the bar. Say whether
   it looks acceptable.
9. [ ] **Multiple screens.** Same as Windows check 10, with an external
   display.
10. [ ] **(CI)** **Nothing to start.** Rename
    `~/Library/Application Support/MineSync/versions` and the bootstrap
    copy is installed again, so this one is hard to provoke. Skip it unless
    it happens on its own.

### Linux

1. [ ] GNOME without the AppIndicator extension: closing the window
   minimizes it, and `app.log` says the tray is unavailable.
