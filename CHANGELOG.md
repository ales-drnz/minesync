## [0.1.7] - 14-12-2026

### Desktop app
**Added**
- Logs and errors in one place. Every part of the app writes to `app.log` (one JSON line per record, 2 MB × 5 files) in `%LOCALAPPDATA%\MineSync\logs`, `~/Library/Logs/MineSync` or `~/.local/state/minesync/logs`. Tokens, passwords, the home folder and the user name are hidden before anything is written.
- An unexpected error opens a dialog with a reference code, «Copia dettagli» (text ready to paste in a chat) and «Apri cartella dei log». The same error again goes only to the log.
- After a run that did not close cleanly the app says so at the next start.
- Settings › Info › Logs: «Apri cartella» and «Esporta pacchetto», a zip with the logs of app and launcher and the installation state, everything redacted.
- The update dialog at startup is the first thing you see. An update already downloaded shows at once, without waiting for the hub; a new one opens the dialog as soon as the hub offers it, with the download progress, and «Riavvia ora» turns on when it is ready.

**Fixed**
- «Esci» from the system tray with a session running and the window hidden did nothing on Windows: the stop never started, the app stayed alive without a window and would not open again. The window now shows first and the stop starts at once; a stop longer than 60 seconds goes on in the background and the app quits at the end.
- An error at startup before the window appeared left a process holding the instance lock, and every later start exited silently. Startup errors are logged, free the lock and exit; a second start that gets no answer from the first one logs it and exits with code 77.
- `instance.json` is written with retries on Windows (Defender, indexer).
- Two quits at once (tray and Alt+F4) opened two dialogs.

### Sessions and sync
**Fixed**
- With the hub down at the end of a session, the final upload is retried while the lock is held, until the lock would expire. If it fails for good the lock is not released: friends see the game as still yours instead of starting an old world.
- A stop during an autosave could start two uploads on the same base. The final upload now waits for the save in progress.
- A `pull.json` left behind after a finished download (Windows, crash) blocked every save and turned off the protection of local changes. Each download now has an id stored with the base, so a finished one is recognised.

### Hub
**Fixed**
- A failed write of `members.json` (full disk, I/O error) crashed the hub, which then restarted in a loop. It is logged and retried; an unhandled asynchronous error no longer stops the hub.
- An upload that stops sending (a laptop going to sleep) held one of the four upload slots forever. After 60 seconds without data it fails and frees the slot.
- Every request carries an `X-Request-Id`: the hub sends it back, puts it in error bodies (`rid`) and in its log lines, so an error a friend copies can be found in the hub log.

### Telegram bot
**Fixed**
- «⚠️ … non salva sull'hub» was a false alarm on idle servers: an autosave with nothing new creates no generation, and an empty server (Minecraft pauses after 60 seconds) never does. The client now reports its successful saves in the lock and the bot counts them. Clients up to 0.1.6 still raise it until they update.
- The same warning came in every session on servers that save every 30 minutes or less often. It now waits for at least three missed autosaves.

### Web UI
**Changed**
- Admin settings look like the settings of the desktop app: sidebar with search, sections with a title and a line about them, label and explanation on the left and the control on the right edge.

### Launcher
**Fixed**
- Errors of the launcher itself go to `launcher.log`, and every exit code of the app is written with its meaning (Windows crash codes, signals).
- A second instance (exit 76) during the trial of an update is no longer counted as a crash and does not roll back a good version.

## [0.1.6] - 01-12-2026

### Desktop app
**Added**
- Settings have their own sidebar, lighter than the one of the app: search on top, then the sections with an icon, the chosen one filled and the others highlighted under the mouse. Each section is a page of its own: Hub, Server, Appearance, Startup and window, Notifications, Network, Info. The top of the page shows the name of the section with what it holds.
- In every row the label and its explanation take the room on the left and the control sits on the right edge. Every row has an explanation under its title.
- Server: the worlds folder, where the folders of new servers go, and the default memory a new server starts with.
- Notifications: «Do not disturb while playing» keeps only session problems while you host.
- Network: «Download in advance» turns off the prefetch of linked servers.
- The «MineSync update ready» notification arrives once per version. Its setting existed but nothing sent it.

**Fixed**
- A worlds folder typed as `~/…` at the first start is the home folder, not a folder named «~».

### Web UI and desktop app
**Fixed**
- The panels whose rows reach the edges (activity, lists) keep their light and dark edge whole. Each row covered it, and the edge looked broken at every row.

### Tests and CI
- A test that hangs fails after 60 seconds with its name, instead of after the default 10 minutes.

## [0.1.5] - 01-12-2026

### Desktop app
**Added**
- At startup the app looks for an update as soon as it reaches the hub and, when one is ready, asks in a dialog in the middle of the window. «Non ora» leaves only the notice at the top and holds until a newer version comes out; «Controlla ora» in the settings shows the dialog again. Never during a session.

**Fixed**
- The prefetch box in the sidebar shows only while it downloads and goes away at 100%, as the bar of the server page does. It dropped back to 0% first.
- The version numbers in the history are whole from #100 up: «#140» read «#1…».

### Web UI
**Changed**
- Each address to join a game sits in its own field with a square copy button beside it, as in the app.
- The header of the Admin area keeps its height when the section changes, and the search sits on the right, on the edge of the boxes below. Changing section or tab updates the page instead of loading it again.
- The Download page ends with the files for every platform: the requirements and the two notes below them are gone.

**Fixed**
- The version numbers in the history are whole from #100 up.

## [0.1.4] - 01-12-2026

### Desktop app
**Added**
- While Gioca downloads the updates of the world, the card shows the progress as it does for uploads: the percentage in the pill, the bytes, the speed, the files and the time left. On a slow connection the time left reads in minutes and hours, not in seconds.

**Fixed**
- The prefetch bar in the sidebar disappears as soon as the download ends. It stayed at 100% for a few seconds while the app read the folder again.

### Hub
**Fixed**
- The Telegram bot announces a server as open when the host reports it ready, not when Gioca is pressed. A host still downloading the updates no longer gets «non salva sull'hub da 30m», and a download that fails or is cancelled sends no message.
- The «non salva» wait counts only while the server is up: while the host restarts it after a crash the wait starts over.

## [0.1.3] - 30-11-2026

### Hub
**Fixed**
- The hub no longer runs out of memory during a long session. Each save kept the size of every block of the world for three hours: with a world of 8 GB and an autosave every 5 minutes, after a few dozen saves the old versions, the world, the players and the mods could no longer be read («Errore interno») and the cleanup failed at every save. A session now keeps them only until its commit.

### Docker
**Changed**
- The image gives the Dart heap 256 MB, from 128, for the head and a version read from disk at the same time with a world of several GB. `DART_VM_OPTIONS` in the compose file changes it.

## [0.1.2] - 30-11-2026

### Desktop app
**Fixed**
- On Windows, a file just written that Windows Defender or the search indexer holds open for a moment no longer stops Gioca with «Accesso negato». Renaming it is retried for about 3 seconds: when the world is downloaded, when mods are installed, when a new server is created and when the app updates itself.

## [0.1.1] - 29-11-2026

### Web UI
**Fixed**
- The play and hosting rankings of a server's statistics show in browsers that run the JavaScript build. They were two grey error boxes: a 64-bit shift is 0 there.
- An avatar has the same face in the web UI and in the app. In the JavaScript build the hash lost digits and gave another face.
- The free-space rule in GiB reads the right threshold from 4 GiB up in the JavaScript build.

### Hub
**Fixed**
- A data folder the hub's user cannot write stops the hub with one message: the folder, the user and the `chown` command. It printed a stack trace at every restart of the container.

### Tests and CI
- The arithmetic shared with the web UI also runs compiled to JavaScript, under Node, in `tools/check.sh`.

## [0.1.0] - 29-11-2026

### Hub
**Added**
- A self-hosted hub keeps the Minecraft servers of a group of friends on a private ZeroTier network. Whoever wants to play hosts the server on their own PC with the latest world, synced back to the hub while they play.
- A linear history of versions for each server: restore of a version or of one file, ZIP export, diff, deletion, and retention that keeps the last versions, those of the last hours and one a day.
- A content-addressed store shared by every server. Large files are cut into chunks by content, so a save uploads only what changed, gzip-compressed.
- A lock with heartbeat: one host at a time, «not responding» after 90 seconds, takeover by an admin with two confirmations.
- Play sessions and statistics, and a test of the host's port from the hub.
- Identity from the ZeroTier network through ZTNET, with no passwords: bootstrap admins in `MINESYNC_ADMINS`, roles from the Admin area. Host, CSRF and security-header checks.
- Settings changed live from the Admin area, with values per server.
- A built-in DNS, optional: `zerotier.<server>.<zone>` answers with the address of whoever hosts now, with an SRV record for the game port.
- A Telegram bot, optional: notifications, `/status` and a topic per server.
- An event log with Server-Sent Events, which the web UI and the apps follow live.
- Serves the web UI, the desktop downloads and the signed updates of the apps.

### Web UI
**Added**
- Overview of the servers and of the activity, a page per server (overview, players, mods, history, administration), downloads, and the Admin area: general, members, history and disk, sessions, protection, exclusions, Telegram, statistics and system.
- English and Italian, light and dark theme, the same pixel design as the app.

### Desktop app
**Added**
- Windows, macOS and Linux, in English and Italian, light and dark theme, three interface sizes.
- Play: the app takes the lock, downloads the latest world, starts the server through a guard, saves without stopping the game, uploads in the background with a bandwidth limit, restarts after a crash, stops with no players and saves on close.
- Local changes are protected: a stale world is backed up before it is replaced.
- History and restore, notifications, tray icon, start with the computer.
- Windows installer per user, macOS dmg, Linux AppImage. The app updates itself from the hub, signed, and goes back to the previous version if the new one does not start. The packages are not code-signed yet.

### Modpacks
**Added**
- `minesync-pack.json` in the server folder describes the mods, so every change of mods is a version on the hub.
- Server mods from Modrinth, with dependencies, updates, side, pins and changes of Minecraft version or loader, checked before anything is touched.
- A new server from scratch, from a `.mrpack` or a Modrinth modpack, or from a folder on the PC.
- The player pack: `.mrpack` export, import into Prism Launcher, a profile for the official launcher (vanilla, Fabric, Quilt), `.mrpack` and mods ZIP from the hub.

### CLI
**Added**
- `minesync` with `login`, `spaces`, `link`, `status`, `pull`, `push`, `verify` and `play`.

### Docker
**Added**
- `ghcr.io/ales-drnz/minesync-hub` for amd64 and arm64: `latest`, `X.Y` and `X.Y.Z` from a `vX.Y.Z` tag. Distroless, read-only, as user 65532.
- A Compose example with ZeroTier and ZTNET, and Linux binaries of the hub for a NAS without Docker.
- The release workflow signs the update manifests and `SHA256SUMS` and publishes the image and the GitHub release.
