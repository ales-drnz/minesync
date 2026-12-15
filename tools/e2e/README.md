# End-to-end checks of the packages

These checks drive the installed packages from outside, as a user would:
they install the package, start MineSync, start it a second time, stage an
update, kill and close it, and read its window, state and logs. They run
only in CI, in the `e2e` job of `.github/workflows/ci.yml`. That job comes
after `package` and uses its artifacts.

**They never run on a developer's machine.** They install MineSync for the
current user and open windows. Without `MINESYNC_E2E_DIST` every check is
skipped, so `tools/check.sh` only analyses them.

## Layout

| Path | What it is |
|---|---|
| `lib/src/host.dart` | What a check needs from the OS: install, launch, processes, kill, window probe. Also the operations on the installation: clone a version, break one, mark one pending, save window bounds. |
| `lib/src/windows_host.dart` | Silent Inno Setup install, processes from `Win32_Process`, the window through user32 (`EnumWindows`, `IsWindowVisible`, `GetMonitorInfo`, `WM_CLOSE`). Taskbar and Explorer control, error message box, screenshots. |
| `lib/src/macos_host.dart` | The dmg copied to `/Applications`, with quarantine on the bootstrap. Starts through `open`. The window comes from CoreGraphics through JXA, which needs no Accessibility or Screen Recording permission. Hide and quit go through `NSRunningApplication`. |
| `lib/src/linux_host.dart` | The AppImage, extracted because runners have no FUSE, with its own XDG folders. It runs under Xvfb, so there is no tray. Windows are not probed on Linux. |
| `test/lifecycle_test.dart` | Every OS: first start, second start, update promoted, broken update rolled back, nothing to start. |
| `test/windows_test.dart` | Installer over a running app, launcher self-update, start at login with and without a taskbar, window saved off screen, closing the window. |
| `test/macos_test.dart` | Dock reopen, start at login in the menu bar, window saved off screen, Cmd+Q. |

The checks in a file run in order on one installation, installed fresh at
the start of the file. The files run one after the other
(`--concurrency=1`).

## How an update is staged

The checks do not download anything. They copy the installed version folder
to a later version (`0.1.8` → `0.1.9-e2e.1`), change the version in its
`.manifest.json` and mark it `pending` in `state.json` under `state.lock`,
as the app's stager would. The download, the signature and the stager are
covered by the launcher's own tests. What is checked here is the launcher on
a real system: the two-phase trial, promotion, rollback and the self-swap.

## Evidence

`MINESYNC_E2E_OUT` collects:

- after every check, `launcher.log`, `state.json`, `app.log` and
  `config.json`;
- the setup logs and screenshots;
- `notes.txt`, with observations that are not pass or fail, such as
  whether the window got the foreground on the runner.

CI uploads this folder as the `e2e-<platform>` artifact.

## Running them by hand

Only on a disposable machine or VM, with the packages of that platform in a
folder:

```bash
cd tools/e2e
MINESYNC_E2E_DIST=/path/to/dist MINESYNC_E2E_OUT=/tmp/e2e dart test --concurrency=1
```
