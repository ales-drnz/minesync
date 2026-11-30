// Su Windows un file appena scritto può restare aperto per un attimo da
// Windows Defender o dall'indicizzazione: la rinomina (e la cancellazione)
// falliscono con «accesso negato» (5) o «file in uso» (32, 33) anche se
// nessun programma di MineSync lo tiene. Si riprova per qualche secondo
// prima di arrendersi; sugli altri sistemi un errore resta subito un errore.
import 'dart:async';
import 'dart:io';

/// Attese tra un tentativo e l'altro: circa 3 secondi in tutto.
const List<Duration> windowsLockDelays = [
  Duration(milliseconds: 50),
  Duration(milliseconds: 100),
  Duration(milliseconds: 200),
  Duration(milliseconds: 400),
  Duration(milliseconds: 800),
  Duration(milliseconds: 1500),
];

/// Vero per gli errori di Windows di un file tenuto aperto da un altro
/// processo: accesso negato, condivisione violata, blocco di una parte.
bool isWindowsLockError(FileSystemException e) {
  final c = e.osError?.errorCode;
  return c == 5 || c == 32 || c == 33;
}

/// Esegue [op]; su Windows, se fallisce per un file tenuto aperto da un
/// altro processo, riprova dopo ciascuna attesa di [delays].
Future<T> retryOnWindowsLock<T>(
  Future<T> Function() op, {
  bool? windows,
  List<Duration> delays = windowsLockDelays,
}) async {
  final retry = windows ?? Platform.isWindows;
  for (var i = 0; ; i++) {
    try {
      return await op();
    } on FileSystemException catch (e) {
      if (!retry || i >= delays.length || !isWindowsLockError(e)) rethrow;
      await Future<void>.delayed(delays[i]);
    }
  }
}

/// Versione sincrona di [retryOnWindowsLock] (attende con [sleep]).
T retryOnWindowsLockSync<T>(
  T Function() op, {
  bool? windows,
  List<Duration> delays = windowsLockDelays,
}) {
  final retry = windows ?? Platform.isWindows;
  for (var i = 0; ; i++) {
    try {
      return op();
    } on FileSystemException catch (e) {
      if (!retry || i >= delays.length || !isWindowsLockError(e)) rethrow;
      sleep(delays[i]);
    }
  }
}

/// Rinomina [f] in [to], riprovando su Windows (vedi [retryOnWindowsLock]).
Future<File> renameRetrying(File f, String to) => retryOnWindowsLock(() => f.rename(to));

/// Versione sincrona di [renameRetrying].
File renameRetryingSync(File f, String to) => retryOnWindowsLockSync(() => f.renameSync(to));
