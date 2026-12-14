# ms_log

Log comune a app, launcher, guard e hub: `package:logging` come API
(`Logger('sync.push')`), un file JSON Lines per processo con rotazione
(2 MiB × 5), redazione di token e percorsi personali, marker per accorgersi
di una chiusura non pulita, testo «Copia dettagli» e pacchetto `.zip` di
diagnostica. Solo `dart:io`: niente Flutter.

| OS | Cartella dei log |
|---|---|
| Windows | `%LOCALAPPDATA%\MineSync\logs` |
| macOS | `~/Library/Logs/MineSync` |
| Linux | `${XDG_STATE_HOME:-~/.local/state}/minesync/logs` |

`MINESYNC_LOG_DIR` la sostituisce, `MINESYNC_LOG_LEVEL` (`fine`, `info`,
`warning`, …) cambia il livello.
