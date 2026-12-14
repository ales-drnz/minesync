// Stato locale di una cartella collegata, in <cartella>/.minesync/:
// la generazione da cui parte la copia locale (base), la cache degli hash e
// i backup delle modifiche locali sovrascritte.
import 'dart:convert';
import 'dart:io';

import 'package:ms_protocol/ms_protocol.dart';

import 'atomic.dart';
import 'scanner.dart';
import 'snapshot.dart';
import 'windows_retry.dart';

/// Generazione da cui parte la copia locale.
final class Base {
  const Base(this.space, this.n, this.digest, this.manifest, {this.pull});

  final String space;
  final int n;
  final String digest;
  final Manifest manifest;

  /// Id del pull che ha scritto questa base: se coincide con quello di un
  /// `pull.json` rimasto, quel pull era finito (vedi
  /// [LocalState.interruptedPull]).
  final String? pull;

  Map<String, Object?> toJson() => {
    'v': 1,
    'space': space,
    'n': n,
    'digest': digest,
    'pull': ?pull,
    'manifest': manifest.toJson(),
  };
}

/// Pull iniziato e non concluso: verso quale generazione.
final class PullTarget {
  const PullTarget(this.n, this.digest, {this.id});
  final int n;
  final String digest;

  /// Id del pull, ripetuto nella base che scrive alla fine.
  final String? id;
}

/// Commit chiesto all'hub di cui non è arrivata la risposta: se l'hub l'ha
/// fatto, la generazione dopo [parentN] ha il digest [digest] ed è nostra.
final class Inflight {
  const Inflight(this.pushId, this.parentN, this.parentDigest, this.digest);
  final String pushId;
  final int parentN;
  final String parentDigest;
  final String digest;
}

/// Accesso alla cartella `.minesync` di una copia locale.
final class LocalState {
  LocalState(this.root) : dir = '$root${Platform.pathSeparator}.minesync';

  final String root;
  final String dir;

  String get _basePath => '$dir${Platform.pathSeparator}base.json';
  String get _pullPath => '$dir${Platform.pathSeparator}pull.json';
  String get _inflightPath => '$dir${Platform.pathSeparator}inflight.json';
  String get cachePath => '$dir${Platform.pathSeparator}cache.json';
  String get backupDir => '$dir${Platform.pathSeparator}backup';
  String get outboxDir => '$dir${Platform.pathSeparator}outbox';
  String get _pendingPath => '$outboxDir${Platform.pathSeparator}pending.json';

  void _ensureDir() => Directory(dir).createSync(recursive: true);

  /// Base salvata, o null se la cartella non è mai stata sincronizzata (o lo
  /// stato è illeggibile: allora si riparte come da zero, mai con dati
  /// inventati). Una base di un altro spazio non vale.
  Base? loadBase(String space) {
    try {
      final j = jsonDecode(File(_basePath).readAsStringSync()) as Map<String, Object?>;
      if (j['space'] != space) return null;
      final m = Manifest.fromJson(j['manifest']);
      final digest = j['digest'] as String;
      if (m.digest() != digest) return null; // stato manomesso o troncato
      return Base(space, j['n'] as int, digest, m, pull: j['pull'] as String?);
    } on Object {
      return null;
    }
  }

  Future<void> saveBase(Base b) async {
    _ensureDir();
    await writeAtomic(_basePath, utf8.encode(jsonEncode(b.toJson())));
  }

  PullTarget? loadPullTarget() {
    try {
      final j = jsonDecode(File(_pullPath).readAsStringSync()) as Map<String, Object?>;
      return PullTarget(j['n'] as int, j['digest'] as String, id: j['id'] as String?);
    } on Object {
      return null;
    }
  }

  Future<void> savePullTarget(PullTarget t) async {
    _ensureDir();
    await writeAtomic(
      _pullPath,
      utf8.encode(jsonEncode({'n': t.n, 'digest': t.digest, 'id': ?t.id})),
    );
  }

  /// Toglie `pull.json`. Su Windows riprova se Defender o l'indicizzatore lo
  /// tengono aperto; se non ci riesce lo lascia: la base scritta dal pull
  /// porta lo stesso id e [interruptedPull] lo riconosce come concluso.
  Future<void> clearPullTarget() async {
    try {
      await retryOnWindowsLock(() => File(_pullPath).delete());
    } on FileSystemException {
      // non c'era, o è rimasto: vedi sopra
    }
  }

  /// Il pull interrotto da riprendere, o null. Un `pull.json` rimasto dopo
  /// un pull finito (la base ha il suo id: è mancata solo la cancellazione)
  /// non conta e viene tolto. Senza questo controllo un file rimasto
  /// bloccava ogni salvataggio e toglieva la protezione delle modifiche
  /// locali alla sessione dopo.
  PullTarget? interruptedPull(String space) {
    final t = loadPullTarget();
    if (t == null) return null;
    final b = loadBase(space);
    if (t.id != null && b != null && b.pull == t.id && b.n == t.n && b.digest == t.digest) {
      try {
        retryOnWindowsLockSync(() => File(_pullPath).deleteSync());
      } on FileSystemException {
        // resta: la prossima volta si riconosce di nuovo
      }
      return null;
    }
    return t;
  }

  Inflight? loadInflight() {
    try {
      final j = jsonDecode(File(_inflightPath).readAsStringSync()) as Map<String, Object?>;
      return Inflight(
        j['pushId'] as String,
        j['parentN'] as int,
        j['parentDigest'] as String,
        j['digest'] as String,
      );
    } on Object {
      return null;
    }
  }

  Future<void> saveInflight(Inflight f) async {
    _ensureDir();
    await writeAtomic(
      _inflightPath,
      utf8.encode(
        jsonEncode({
          'pushId': f.pushId,
          'parentN': f.parentN,
          'parentDigest': f.parentDigest,
          'digest': f.digest,
        }),
      ),
    );
  }

  Future<void> clearInflight() async {
    try {
      await File(_inflightPath).delete();
    } on FileSystemException {
      // non c'era
    }
  }

  /// Istantanea in attesa di caricamento, o null.
  Snapshot? loadPending(String space) {
    try {
      final j = jsonDecode(File(_pendingPath).readAsStringSync()) as Map<String, Object?>;
      return Snapshot.fromJson(j, space);
    } on Object {
      return null;
    }
  }

  Future<void> savePending(String space, Snapshot s) async {
    Directory(outboxDir).createSync(recursive: true);
    await writeAtomic(_pendingPath, utf8.encode(jsonEncode(s.toJson(space))));
  }

  Future<void> clearPending() async {
    try {
      await File(_pendingPath).delete();
    } on FileSystemException {
      // non c'era
    }
  }

  HashCache loadCache() => HashCache.load(cachePath);

  Future<void> saveCache(HashCache c) async {
    _ensureDir();
    await c.save(cachePath);
  }
}
