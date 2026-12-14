# ms_log

Logging shared by the app, launcher, guard and hub: `package:logging` as the
API (`Logger('sync.push')`), one JSON Lines file per process with rotation
(2 MiB × 5), redaction of tokens and personal paths, a marker to notice an
unclean shutdown, the «Copia dettagli» text and the diagnostics `.zip`
bundle. `dart:io` only: no Flutter.

| OS | Log folder |
|---|---|
| Windows | `%LOCALAPPDATA%\MineSync\logs` |
| macOS | `~/Library/Logs/MineSync` |
| Linux | `${XDG_STATE_HOME:-~/.local/state}/minesync/logs` |

`MINESYNC_LOG_DIR` overrides it, `MINESYNC_LOG_LEVEL` (`fine`, `info`,
`warning`, …) changes the level.
