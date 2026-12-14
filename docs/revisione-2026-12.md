# Revisione backend — 14 dicembre 2026 (0.1.6)

Ci sono state tre revisioni indipendenti, in sola lettura:
1. hub (`apps/hub`, `ms_protocol`);
2. sync e sessione (`ms_core`, `ms_session`, `ms_modpack`, `ms_minecraft`, `guard`, stato del desktop);
3. ciclo di vita dell'app (launcher, aggiornamenti, istanza singola, finestra e barra di sistema).

Ogni punto è stato verificato seguendo il codice fino in fondo. I punti hub #1 e #3 sono stati anche riprodotti eseguendo il codice. ✔ indica un punto già corretto in questo giro.

`REVISIONE.md` nella radice riguarda la vecchia versione Go e non vale più.

## Il caso segnalato: dopo «Esci» dalla barra di sistema, su Windows l'app non si riapre

Cause, dalla più probabile:

1. **✔ Sessione attiva con la finestra nascosta.**
   - «Esci» apriva il dialogo di arresto nella finestra nascosta.
   - Su Windows una finestra nascosta mette l'app in stato `hidden`, e in quello stato Flutter non disegna fotogrammi. L'arresto partiva in `addPostFrameCallback`, quindi non partiva mai: niente arresto, lock dell'istanza tenuto.
   - L'utente vedeva «non succede niente». Al lancio successivo la finestra compariva con il dialogo e si chiudeva da sola.
   - Correzione: `confirmQuit` mostra prima la finestra e l'arresto parte in un microtask.
2. **✔ Processo «zombie» che tiene il lock.**
   - Un errore fra la presa del lock e `runApp` lasciava vivo un processo senza finestra, perché il runner mostra la finestra solo al primo frame.
   - Da lì ogni avvio successivo diventava una seconda istanza muta: usciva dopo 5 s scrivendo solo su stderr, che in un exe GUI non si vede.
   - Possibili inneschi: `instance.json` rinominato senza retry (Defender/indicizzatore), oppure `config.json` illeggibile.
   - Correzione:
     - l'avvio è protetto: in caso di errore registra, libera l'istanza ed esce con 1;
     - `instance.json` viene scritto con retry, poi sul posto se serve;
     - il lock viene liberato se la creazione dell'istanza fallisce;
     - la seconda istanza che non riceve risposta lo scrive nel log con il pid ed esce con 77.
3. **Prova dell'aggiornamento al primo avvio dopo «Esci»** (da fare).
   - Se Defender scansiona l'exe nuovo per più di 60 s, il launcher lo uccide e lo segna «bad» al primo timeout.
   - Correzione proposta: marker in due fasi, prima «started» e poi «healthy»; un timeout conta come tentativo, non come «bad» immediato.
4. **Finestra mostrata dietro le altre** (da fare).
   - Windows rifiuta `SetForegroundWindow` a un processo che non è in primo piano.
   - Correzione proposta: `AllowSetForegroundWindow` via FFI, nel launcher e nella seconda istanza.
5. **Processo vivo dopo `PostQuitMessage`.** È poco probabile: i lock sono già liberi a quel punto.

Correzioni collegate, già fatte:
- ✔ Due uscite insieme (Esci + Alt+F4) aprivano due dialoghi e facevano due `dispose`: ora c'è un'uscita sola alla volta.
- ✔ «Finita in background» usciva con `exit(0)` saltando `dispose`, lasciando icona fantasma e `instance.json` vecchio: ora passa da `quitNow()`.
- ✔ La seconda istanza esce con 76: durante una prova il launcher non lo conta come crash e non fa rollback di una versione buona.
- ✔ Allo scadere dei 60 s, con il caricamento finale ancora in corso, l'app usciva lasciando il lock preso e il mondo non salvato: ora continua in background ed esce alla fine.

## Hub

| # | Grav. | Dove | Problema → correzione |
|---|---|---|---|
| H1 ✔ | **Alta** | `members.dart:424-431` | Una scrittura di `members.json` fallita (ENOSPC, EIO) diventa un errore non gestito e l'hub esce con 255. Con il disco pieno si entra in un ciclo di riavvii (riprodotto). Anche `meta/sessions.dart:320-330` cattura solo `FileSystemException`. → ✔ la scrittura fallita va nel log e si riprova alla modifica dopo, `setRole` la riferisce, le sessioni catturano ogni errore, `main` gira in `runZonedGuarded` |
| H2 ✔ | **Alta** | `store.dart:1692-1709`, `server.dart:150` | Un upload fermo, per esempio un portatile in sospensione su ZeroTier, tiene per sempre un permesso del semaforo: dopo 4 casi nessuno può più salvare. → ✔ timeout di inattività sul corpo (`StoreOptions.uploadIdle`, 60 s): l'upload fermo fallisce e libera il posto. SO_KEEPALIVE non aggiunto |
| H3 | Media | `events.dart:57` | Un byte UTF-8 rovinato in `events/` impedisce all'hub di partire (riprodotto). → decodificare riga per riga con `allowMalformed`, aggiungere `\n` prima di accodare |
| H4 | Media | `config.dart:26`, `Dockerfile` | Il limite JSON di 64 MiB è incompatibile con un heap di 256 MB: un manifest grosso esaurisce la memoria. → abbassare il limite o alzare l'heap, semaforo sui `begin` |
| H5 | Media | `store.dart:1686`, `blobs.dart` | ENOSPC a metà scrittura arriva al client come 500 `internal` invece di `disk_full`. Nessun tetto alla dimensione di un blob. → mappare errno 28 su `diskFull`, rifiutare blob più grandi di `chunkMax` |
| H6 | Media | `store.dart:1818-1823` | Gli errori di retention e GC automatiche vengono ignorati (`.ignore()`). → log ed evento `gcError` |
| H7 | Media/bassa | `events.dart:62-133` | Dopo un riavvio il seq può tornare indietro e la web UI scarta gli eventi nuovi. → salvare il seq massimo, o un'epoca |
| H8 | Bassa | `store.dart:844-846` | `deleteSpace` risponde 500 dopo il punto di non ritorno. |
| H9 | Bassa | `server.dart:838,991`, `models.dart:135,722` | Un input malformato produce `TypeError`, quindi 500 con stack invece di 400. La porta del lock non viene validata. |
| H10 | Bassa | `store.dart:1641,1756` | La dimensione dichiarata di un blob già presente non viene verificata. |
| H11 | Bassa | `meta/pack.dart:205` | Il download del pacchetto tiene il lease senza watchdog. `PackRoutes.forget` non viene mai chiamato. |

## Sync e sessione

| # | Grav. | Dove | Problema → correzione |
|---|---|---|---|
| S1 ✔ | **Alta** | `local_state.dart:302-308`, `engine.dart` | Un `pull.json` rimasto su disco (cancellazione senza retry su Windows, oppure un crash) blocca ogni salvataggio. Alla sessione dopo disattiva la protezione delle modifiche locali e sovrascrive la partita, con un backup che l'utente non vede. → ✔ ogni pull ha un id ripetuto nella base: un `pull.json` con lo stesso id della base è un pull finito e si toglie (`LocalState.interruptedPull`); cancellazione con `retryOnWindowsLock` |
| S2 ✔ | **Alta** | `session.dart:612-615,743-769` | Uno stop o un crash durante un autosave avviano due push in parallelo sulla stessa base: gli ultimi minuti restano solo in locale. → ✔ il caricamento finale aspetta il ciclo in corso; dopo il suo inizio nessun ciclo né caricamento nuovo. Il test non riproduce la corsa (dipende dai tempi) |
| S3 | ✔ | `app_dialogs.dart:264` | Uscita dopo 60 s con il push finale in corso. Corretto (vedi sopra). |
| S4 ✔ | **Alta** | `session.dart:315-355,772` | Il lock viene rilasciato anche quando il push finale è fallito, e `_releaseLater` non ritenta il push: un amico gioca su un mondo vecchio. → ✔ con l'hub giù il caricamento finale si ritenta tenendo il lock fino alla sua scadenza; se fallisce del tutto il lock non si rilascia |
| S5 | Media/alta | `engine.dart:984-988` | `clearOutbox()` cancella senza retry: su Windows il push finale salta. |
| S6 | Media | `engine.dart:325-331,396` | Le cancellazioni del pull falliscono in silenzio e il push successivo resuscita i file. |
| S7 | Media | `app_state.dart:788-806` | Il pre-scarico non esclude lo spazio della sessione in avvio: due motori lavorano sulla stessa cartella. |
| S8 | Media | `modpack_state.dart:794-893`, `files.dart:450` | «Applica» del modpack modifica la cartella senza lock; una cancellazione fallita la lascia a metà. |
| S9 | Media | `guard.dart:633`, `session_state.dart:591` | Nessun controllo di un java orfano ancora vivo quando parte una nuova sessione. → PID file del guard |
| S10 | Media/bassa | `session_state.dart:764-785` | «Tieni il mio» riscrive la base prima del push. |
| S11 | Bassa | `session.dart:647-655` | Se `save-on` fallisce non viene ritentato. |
| S12 | Bassa | `guard.dart:659-663` | Su POSIX, quando il guard rinuncia a uccidere i processi, il client non usa il fallback. |

## Launcher e aggiornamenti (altri punti)

- ✔ Il launcher moriva senza traccia, perché `run()` aveva solo `finally`: ora ogni errore va in `launcher.log`, e il codice d'uscita dell'app viene descritto (crash nativi Windows, segnali).
- L'aggiornamento del launcher non è transazionale: se il secondo rename fallisce, `MineSync.exe` non esiste più (`launcher.dart:365`). → in caso di errore rimettere `.old`.
- `_runSecondary` non sorveglia l'app: un'uscita 75 da lì non riavvia (`launcher.dart:126`).
- Il rollback della `current` senza `previous` restituisce 1 in silenzio (`launcher.dart:274`).
- Installer: `WriteInstallState` scrive `state.json` senza `state.lock` (`minesync.iss:91`).
- Stager: controllo e rename della cartella finale sono separati (`stager.dart:238`).
- `renameRetry` del launcher ritenta anche gli errori permanenti (`fsutil.dart:28`).
- L'icona del tray risulta «disponibile» anche se `LoadImage` o `NIM_ADD` falliscono (`desktop_platform.dart:122`).

## Log ed errori (fatto in questo giro)

Il pacchetto `packages/ms_log` è usato da app e hub. Il launcher tiene il suo `launcher.log` e ora registra i codici d'uscita.

- Una riga JSON per record in `app.log`, con rotazione (2 MiB × 5) e scrittura immediata. Il file sta in `%LOCALAPPDATA%\MineSync\logs`, `~/Library/Logs/MineSync` o `~/.local/state/minesync/logs`.
- Redazione di token, password, Bearer, JWT, URL del bot Telegram, cartella personale e nome utente.
- Cattura di tutti gli errori: `FlutterError.onError`, `PlatformDispatcher.onError`, errori degli isolate, `debugPrint`. Un errore nuovo apre un dialogo con il riferimento e «Copia dettagli»; quelli ripetuti vanno solo nel log.
- Marker `app.session`: se l'esecuzione precedente non si è chiusa bene, l'app lo dice all'avvio.
- In Impostazioni › Informazioni:
  - «Copia info diagnostiche» copia intestazione e ultime 200 righe di app, launcher e guard;
  - «Apri cartella» apre la cartella dei log;
  - «Esporta pacchetto» crea uno .zip con diagnostica, log, `launcher.log` e `state.json`, tutto redatto.
- `X-Request-Id`: lo sceglie il client, l'hub lo rimanda, lo mette nel corpo degli errori (`rid`) e nei suoi log. `ApiError.requestId`.

Prossimi passi:
- collegare la diagnostica del guard (oggi `GuardClient.diagnostics` non è letto da nessuno e `logPath` non viene passato);
- portare nel log gli errori oggi ingoiati, elencati nelle revisioni: retention/GC, `clearPullTarget`, `PullResult.backup`, `_releaseLater`;
- log JSON dell'hub con livello da env e vista «Log» nell'admin web filtrabile per `rid`;
- invio del pacchetto all'hub (`POST /diagnostics`) da un clic esplicito.

## Messaggi del bot Telegram (revisione del 14 dicembre)

| Messaggio | Parte quando | Esito |
|---|---|---|
| 🟢 «è aperto» | lock `play` con il server pronto (`ready`), da evento o dalla sorveglianza ogni 5 s | corretto; un push manuale o lo scaricamento prima del gioco non lo fanno partire |
| 🔴 «è chiuso» | `unlock`, `force`, lock sparito o cambiato; dopo 1 minuto di coalescenza (riaperture rapide dello stesso host non danno messaggi) | corretto |
| ⚠️ «il client di X non risponde più» (dentro 🔴) | lock oltre il TTL (90 s senza battiti) | giusto quando il client sparisce (crash, sospensione, la vecchia uscita dalla barra di sistema). Con il caricamento finale fallito per disco pieno ora il lock resta (S4) e compare questa riga: l'avviso del disco è già arrivato prima |
| ⚠️ «non salva sull'hub da…» | nessun salvataggio per `pushWarnMinutes` (30) a server pronto | **✔ falso allarme corretto**: contava solo le generazioni nuove, e un server vuoto (Minecraft si mette in pausa dopo 60 s) salva senza niente da caricare. Ora il client manda nel lock `saves`, il conto dei salvataggi riusciti, e il bot lo usa. **✔** Soglia almeno pari a tre salvataggi mancati: con salvataggi ogni 30 minuti o più l'avviso partiva in ogni sessione |
| 💾 disco quasi pieno / pieno | sotto 2× soglia (al più ogni 6 h) / sotto soglia (al più ogni ora) | corretto |
| 📊 /status | comando nella chat configurata, nel topic dello spazio solo quello spazio | corretto |
| ✅ prova | pulsante «Invia prova» | corretto |

I client fino alla 0.1.6 non mandano `saves`: con loro il falso allarme resta finché non si aggiornano.
