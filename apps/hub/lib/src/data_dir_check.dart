// Data folder check at startup: if the process user cannot write to it
// (typical with a bind mount owned by another user on the NAS), the hub
// stops with a single message and the command to fix it, instead of a stack
// trace repeated at every container restart.
import 'dart:io';

/// Null if [dir] exists (or can be created) and is writable; otherwise the
/// message to print. [uid] and [gid] are only used for the message (default:
/// those of the process, read from /proc on Linux).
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

/// Effective uid and gid from /proc/self/status (Linux only).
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
