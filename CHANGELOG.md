## [0.2.0] - 28-12-2026

**Added**
- Crimson, a red style from the Nether, beside Prato and Abisso.
- The interface size goes from 100% to 200% in steps of 25%.
- A server says "Uploading" when someone is only uploading, in the app and on the hub.
- While the hub cannot be reached, a notice counts down to the next try and has a button to try at once.
- The app says when the disk of the hub is nearly full or full.
- The activity has filters in the app too.
- The history shows the damaged files of a version in the app.
- The hub has a button that copies the address in the list of servers.
- The mods on the hub have filters for server only, players only and disabled.
- A mod or a version open on the hub has its own link.
- The hub asks before you leave Admin with a value to correct.
- When the files of the hub replace yours at the start, the session says where the copies are.
- What happens to a server after the app is gone is in `guard.log`, beside the other logs.

**Changed**
- A new look on every page of the app and the hub, with the same shapes, words and colours in both.
- A new icon.
- The list of servers in the app says who is playing.
- A session shows its five steps, with the speed, the time left and the files of a transfer.
- On the hub, retention rules and space are in the history of the server.
- On a phone, the places of the hub are in a bar at the bottom.
- A cleanup says how many versions and how much space, server by server, before it asks.
- The dialogs that force a server or solve a conflict say what each choice puts at risk.
- Sizes are in MB and GB everywhere.
- The details you copy from an error and the exported logs are in English.

**Fixed**
- Closing a server during a save no longer uploads a half-written world.
- After a crash, a world that could not be uploaded is tried again before the server is free for the others.
- A crash during a save uploads one version, before the server restarts.
- A server cannot be opened on a PC that is applying changes to its mods.
- Changing only the version of Minecraft no longer asks about a change of loader.
- The pack for the players says when it cannot be read, where it kept loading.
- A value changed back in Admin while it is being saved is no longer lost.
- An open page of the hub reads its data again when the connection comes back.
- On a phone, Back closes the mod or the version you opened on the hub.
- "Copy address" no longer copies the name of a server without an address.
- At large interface sizes, the window can always be made to fit the screen.
- `minesync play` waits until the server is free before it exits when the hub does not answer.
- Uploads from the app show its real version.

## [0.1.8] - 15-12-2026

**Changed**
- Uploads and downloads use zstd with a hub on 0.1.8, with about five times less processor time to compress than gzip.
- Downloads are as small as uploads, and new saves take about 20% less disk on the hub.
- The messages of the hub in the terminal and in the log are in English.

**Fixed**
- An upload uses little memory whatever the size of the world, where it took about 1 GB for each GB.
- A file that a download could not delete no longer comes back for everyone at the next upload.
- On Windows, a file held by the antivirus no longer makes the app skip the last upload of a session.
- "Upload local changes" asks again when its upload fails, and no longer forgets the conflict.
- Saving is turned back on within seconds when the server refuses it after an autosave.
- A server left running by an earlier session is waited for or stopped before the next one starts.
- Applying a change of mods holds the server on the hub, and puts the folder back when it fails halfway.
- Downloads in advance stay out of a folder that a session or a change of mods is using.
- Opening the app again brings its window to the front on Windows, and shows it on macOS.
- Closing the window no longer hides the app when the system shows no tray icon.
- The window fits the screen at the first start, and when its old screen is gone.
- On Windows, the window no longer pops up when the app starts at login in the tray.
- On Windows, closing the app no longer ends in a crash.
- On macOS, Cmd+Q and "Quit" in the Dock stop and upload the session first.
- On macOS, hiding the window in the menu bar no longer quits the app.
- On macOS, Gatekeeper no longer blocks an update, and start at login works for an app opened from Downloads or a disk image.
- An update that is only slow to start is tried again, and no longer rolled back at once.
- A restart asked by the app is no longer lost while a second launcher waits.
- The launcher shows a dialog when no version can start, and keeps a complete log.
- On Windows, the launcher no longer exits at once from the Start menu, a shortcut or Explorer.
- On Windows, the installer closes a running MineSync, so a silent update no longer stops.
- A damaged line in the event log no longer stops the hub from starting or hides the next event.
- Clients no longer miss new events after the hub restarts.
- A very large upload no longer runs the hub out of memory: a list of files can be up to 16 MiB.
- The hub says that its disk is full, where it answered with an internal error.
- A cleanup that fails is shown in the activity.

## [0.1.7] - 14-12-2026

**Added**
- The app writes a log, with tokens, passwords, the home folder and the user name hidden.
- An unexpected error opens a dialog with a reference code, and buttons to copy the details and open the logs.
- The app says at the next start when the last run did not close cleanly.
- The settings export the logs of the app and the launcher as a ZIP.
- An error of the hub carries an ID that is also in its log.

**Changed**
- The update dialog is the first thing you see at the start, with the progress of the download.
- The Admin area of the hub looks like the settings of the app.

**Fixed**
- On Windows, "Quit" in the tray works during a session with the window hidden.
- An error at the start no longer leaves a process that keeps the app from opening again.
- When the hub is down at the end of a session, the last upload is tried again, and the server stays yours if it fails.
- Stopping during an autosave no longer starts two uploads.
- A download that had finished no longer blocks the next saves after a crash.
- A full disk no longer makes the hub restart in a loop.
- An upload that stops sending for 60 seconds frees its place on the hub.
- The Telegram bot no longer warns about missing saves when nobody has played or when the server saves rarely.
- Opening the app twice during the trial of an update no longer rolls it back.

## [0.1.6] - 01-12-2026

**Added**
- The settings have a sidebar with a search, a page for each section and an explanation for each row.
- Settings for the folder of new servers and for the memory they start with.
- "Do not disturb while playing" keeps only the notifications about problems with the session.
- "Download in advance" can be turned off.
- A notification for each new version that is ready.

**Fixed**
- A worlds folder typed as `~/` at the first start is the home folder.
- The panels with lists keep their edges whole.

## [0.1.5] - 01-12-2026

**Added**
- The app looks for an update at the start and asks before it installs it, never during a session.

**Changed**
- On the web pages, each address to join a game has its own button to copy it.
- Changing section in the Admin area no longer loads the page again.
- The Download page ends with the files for every platform.

**Fixed**
- The progress of a download in advance no longer drops to 0% before it goes away.
- The numbers of the versions are whole from #100 up.

## [0.1.4] - 01-12-2026

**Added**
- While Play downloads the world, the card shows the percentage, the speed, the files and the time left.

**Fixed**
- The bar of a download in advance goes away as soon as the download ends.
- The Telegram bot announces a server when it is ready, and not when Play is pressed.
- The Telegram bot no longer warns about missing saves while the host downloads or restarts the server.

## [0.1.3] - 30-11-2026

**Changed**
- The Docker image gives the hub 256 MB of memory, and `DART_VM_OPTIONS` changes it.

**Fixed**
- The hub no longer runs out of memory during a long session with a large world.

## [0.1.2] - 30-11-2026

**Fixed**
- On Windows, a file held for a moment by the antivirus or the search indexer no longer stops Play, an update or a change of mods.

## [0.1.1] - 29-11-2026

**Fixed**
- The rankings in the statistics of a server show in every browser.
- An avatar has the same face on the web pages and in the app.
- The rule on free disk space reads the right value from 4 GiB up.
- The hub says which folder it cannot write and how to fix it, and no longer restarts with an error trace.

## [0.1.0] - 29-11-2026

**Added**
- First release: a hub to host yourself, with an app for Windows, macOS and Linux.
- Play takes the server, downloads the latest world, starts it on your PC and saves it back to the hub.
- One host at a time, and a host that is silent for 90 seconds shows as not responding.
- Autosaves that do not stop the game, with a limit on the upload speed.
- The server restarts after a crash and stops when nobody plays.
- A history of versions, to compare, restore, export as a ZIP or delete.
- A save uploads only the parts of the files that changed.
- Changes that never reached the hub are backed up before they are replaced.
- Mods from Modrinth with their dependencies, updates and changes of Minecraft version or loader.
- New servers from scratch, from a modpack or from a folder on the PC.
- A pack for the players, for Prism Launcher and the official launcher.
- Members come from the ZeroTier network through ZTNET, with no passwords.
- An optional DNS that gives each server a fixed address.
- An optional Telegram bot with notifications and `/status`.
- Web pages with the servers, the history, the statistics, the downloads and an Admin area.
- Signed updates from your own hub, with a return to the previous version when the new one does not start.
- A command line, `minesync`.
- English and Italian, with a light and a dark theme.
- The hub as a Docker image for `amd64` and `arm64`, and as a Linux binary.
