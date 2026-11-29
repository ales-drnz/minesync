// Controllo della cartella dei dati all'avvio: se l'utente del processo non
// può scriverci (tipico con un bind mount di un altro utente sul NAS),
// l'hub si ferma con un messaggio solo e il comando per sistemare, invece di
// uno stack trace ripetuto a ogni riavvio del container.
import 'dart:io';

/// Null se [dir] esiste (o si può creare) e ci si può scrivere; altrimenti
/// il messaggio da stampare. [uid] e [gid] servono solo al messaggio
/// (predefinito: quelli del processo, letti da /proc su Linux).
String? dataDirProblem(String dir, {String? uid, String? gid}) {
  try {
    Directory(dir).createSync(recursive: true);
    final probe = File('$dir/.minesync-write-test-$pid');
    probe.writeAsStringSync('ok', flush: true);
    probe.deleteSync();
    return null;
  } on FileSystemException catch (e) {
    final ids = uid != null ? (uid, gid ?? uid) : _processIds();
    final who = ids == null ? "l'utente del processo" : "l'utente ${ids.$1}:${ids.$2}";
    final chown = ids == null ? '' : '\n  sudo chown -R ${ids.$1}:${ids.$2} <cartella sul NAS>';
    return 'hub: la cartella dei dati $dir non è accessibile in scrittura per $who '
        '(${e.osError?.message ?? e.message}).\n'
        'Dai la cartella montata su $dir a quell\'utente, per esempio:$chown\n'
        "oppure imposta nel compose `user:` con uid:gid del proprietario della cartella.";
  }
}

/// uid e gid effettivi da /proc/self/status (solo Linux).
(String, String)? _processIds() {
  try {
    String? uid, gid;
    for (final l in File('/proc/self/status').readAsLinesSync()) {
      final f = l.split(RegExp(r'\s+'));
      if (f.length > 2 && f[0] == 'Uid:') uid = f[2];
      if (f.length > 2 && f[0] == 'Gid:') gid = f[2];
    }
    return uid == null || gid == null ? null : (uid, gid);
  } on FileSystemException {
    return null;
  }
}
