part of '../engine.dart';

/// Pull: the folder becomes the hub head.
extension SyncPull on SyncEngine {
  /// Brings the folder to the hub head.
  Future<PullResult> pull({bool discardLocal = false, CancelToken? cancel}) async =>
      (await _pull(discardLocal: discardLocal, cancel: cancel))!;

  /// The pull check without downloading or touching files: throws the same
  /// `dirtyLocal` [SyncException] that [pull] would (local changes not to be
  /// lost). It does not need the lock: the session uses it before taking it,
  /// so a conflict does not leave a game that never started in the History.
  Future<void> checkPull() => _pull(checkOnly: true);

  Future<PullResult?> _pull({
    bool discardLocal = false,
    CancelToken? cancel,
    bool checkOnly = false,
  }) async {
    final ct = cancel ?? CancelToken();
    await _adoptInflight();
    final details = await _api(() => client.space(space));
    final headSummary = details.summary.head;
    final Manifest remote;
    final int remoteN;
    final String remoteDigest;
    if (headSummary == null) {
      remote = Manifest.empty;
      remoteN = 0;
      remoteDigest = emptyDigest;
    } else {
      final Generation g;
      try {
        g = await _retry(() => client.generation(space, n: headSummary.n));
      } on FormatException catch (e) {
        throw SyncException(SyncErrorKind.badManifest, message: '$e', cause: e);
      } on ManifestError catch (e) {
        throw SyncException(SyncErrorKind.badManifest, message: '$e', path: e.path, cause: e);
      }
      if (g.manifest.digest() != g.digest) {
        throw const SyncException(SyncErrorKind.badManifest, message: 'digest mismatch');
      }
      remote = g.manifest;
      remoteN = g.n;
      remoteDigest = g.digest;
    }
    ct.check();

    Directory(root).createSync(recursive: true);
    final ex = _known = Exclusions(details.exclusions);
    _guard = details.settings?.protection ?? const ProtectionSettings();
    final base = state.loadBase(space);
    final interrupted = state.interruptedPull(space) != null;
    final scan = await _scan(ex);
    final local = scan.manifest;
    ct.check();

    // Work at risk: local files different from both the base and the hub.
    final atRisk = <String>[];
    for (final e in local.files.entries) {
      final r = remote[e.key];
      if (r != null && r.sameContent(e.value)) continue;
      final b = base?.manifest[e.key];
      if (b != null && b.sameContent(e.value)) continue;
      atRisk.add(e.key);
    }
    // Files skipped by the scan (unreadable, unstable, case duplicates) but
    // present on disk: the content is unknown. If the hub did not change
    // them with respect to the base they stay as they are; otherwise they
    // are at risk like a local change (with "discard local" always).
    final blind = <String>{};
    final untouched = <String>{};
    for (final p in scan.skipped) {
      final r = remote[p];
      if (r == null || FileSystemEntity.typeSync(_os(p)) != FileSystemEntityType.file) continue;
      final b = base?.manifest[p];
      if (!discardLocal && b != null && b.sameContent(r)) {
        untouched.add(p);
      } else if (blind.add(p)) {
        atRisk.add(p);
      }
    }
    final removedLocally = [
      for (final p in base?.manifest.files.keys ?? const <String>[])
        if (local[p] == null && !scan.skipped.contains(p)) p,
    ];

    if (remoteN == 0 && !local.isEmpty) {
      if (discardLocal) {
        throw const SyncException(SyncErrorKind.emptyRemote, message: 'hub is empty, push instead');
      }
      throw SyncException(
        SyncErrorKind.dirtyLocal,
        changed: local.files.keys.toList(),
        base: base?.n,
        head: 0,
        message: 'local files, empty hub',
      );
    }

    String? backup;
    final warnings = <String>[];
    if (atRisk.isNotEmpty) {
      if (!discardLocal && !interrupted) {
        final diverged = base == null || base.n != remoteN || base.digest != remoteDigest;
        throw SyncException(
          SyncErrorKind.dirtyLocal,
          diverged: diverged,
          changed: atRisk,
          removed: removedLocally,
          base: base?.n,
          head: remoteN,
          message: 'unpushed local changes',
        );
      }
      if (!checkOnly) {
        final (dir, failed) = await _backup(atRisk, blind);
        backup = dir;
        if (dir != null) {
          // now, not with the result: a pull that fails later has none
          _log.info(
            '${atRisk.length - failed.length} local files copied to $dir before the pull '
            'replaces them',
          );
        }
        // without a copy nothing is overwritten: the local file stays
        for (final p in failed) {
          untouched.add(p);
          warnings.add('unreadable kept: $p');
        }
      }
    }
    if (checkOnly) return null;

    // Plan: deletions, writes, permissions only.
    final skipped = scan.skipped.toSet();
    final toDelete = [
      for (final p in local.files.keys)
        if (remote[p] == null) p,
    ];
    final toWrite = <String>[];
    final chmodOnly = <String>[];
    for (final e in remote.files.entries) {
      if (skipped.contains(e.key)) {
        // unreadable or locked locally: it is written (after the backup),
        // unless it must be left as it is
        if (!untouched.contains(e.key)) toWrite.add(e.key);
        continue;
      }
      final l = local[e.key];
      if (l == null) {
        toWrite.add(e.key);
      } else if (l.h != e.value.h || l.size != e.value.size) {
        toWrite.add(e.key);
      } else if (l.x != e.value.x) {
        chmodOnly.add(e.key);
      }
    }
    final need = toWrite.fold<int>(0, (a, p) => a + remote[p]!.size);
    if (need > 0) {
      final free = diskSpace(root).free;
      if (free < need + localDiskMargin) {
        throw SyncException(SyncErrorKind.localDiskFull, message: 'need $need bytes, free $free');
      }
    }

    final pullId = _randomHex(8);
    await state.savePullTarget(PullTarget(remoteN, remoteDigest, id: pullId));

    // temporary files left by interrupted writes (kill, power off)
    for (final p in scan.parts) {
      try {
        File(p).deleteSync();
      } on FileSystemException {
        // already gone
      }
    }

    // Before the writes only the files that free a name to write are
    // deleted (even one that changes only by case on case-insensitive file
    // systems, or a file in place of a folder). The others are deleted
    // later: their pieces are still needed as local sources (a moved file
    // or a renamed folder are not downloaded again).
    final names = <String>{};
    for (final p in toWrite) {
      final k = caseFoldKey(p);
      names.add(k);
      for (var i = k.indexOf('/'); i >= 0; i = k.indexOf('/', i + 1)) {
        names.add(k.substring(0, i));
      }
    }
    // A deletion that fails must not be forgotten: the base saved below says
    // the file is gone, so the next push would find it as a new local file
    // and upload it again for everyone. It is retried while another process
    // holds it (Windows); if it is still there the pull fails after the
    // writes, without saving the base, and `pull.json` keeps it interrupted:
    // pushes are refused and the next pull resumes and deletes it.
    FileSystemException? undeleted;
    void delete(String p) {
      final path = _os(p);
      try {
        retryOnWindowsLockSync(() => File(path).deleteSync());
      } on FileSystemException catch (e) {
        // already gone is fine
        if (FileSystemEntity.typeSync(path, followLinks: false) != FileSystemEntityType.notFound) {
          undeleted ??= e;
        }
      }
    }

    final deferred = <String>[];
    for (final p in toDelete) {
      if (names.contains(caseFoldKey(p))) {
        delete(p);
      } else {
        deferred.add(p);
      }
    }

    var chmodWarned = false;
    void chmod(String p, bool x) {
      if (!setExecutable(_os(p), x) && !chmodWarned) {
        chmodWarned = true;
        warnings.add('chmod refused: $p');
      }
    }

    final sources = _localSources(local, scan);
    final total = need;
    var done = 0;
    var filesDone = 0;
    // the hashes just computed by the scan, for the files that remain
    final cacheOut = Map<String, CacheEntry>.of(scan.cache.entries)
      ..removeWhere((k, _) => remote[k] == null);
    await _forEachLimited(toWrite, parallel, (p) async {
      ct.check();
      final e = remote[p]!;
      await _writeFile(p, e, sources, ct, (n) {
        done += n;
        _byteProgress(
          SyncProgress(
            'download',
            done: done,
            total: total,
            files: filesDone,
            totalFiles: toWrite.length,
          ),
        );
      });
      if (e.x) chmod(p, true);
      final st = FileStat.statSync(_os(p));
      cacheOut[p] = CacheEntry(
        size: e.size,
        mtime: st.modified.microsecondsSinceEpoch,
        h: e.h,
        chunks: e.chunks,
        x: e.x,
      );
      filesDone++;
    });
    for (final p in chmodOnly) {
      chmod(p, remote[p]!.x);
      final c = cacheOut[p];
      if (c != null) {
        cacheOut[p] = CacheEntry(
          size: c.size,
          mtime: c.mtime,
          h: c.h,
          chunks: c.chunks,
          x: remote[p]!.x,
        );
      }
    }
    deferred.forEach(delete);
    if (undeleted != null) throw undeleted!;
    _pruneEmptyDirs(ex);

    await state.saveBase(Base(space, remoteN, remoteDigest, remote, pull: pullId));
    await state.saveCache(HashCache(cacheOut));
    await state.clearPullTarget();
    for (final w in warnings) {
      _log.warning('pull: $w');
    }
    return PullResult(
      n: remoteN,
      written: toWrite.length,
      deleted: toDelete.length,
      backup: backup,
      warnings: warnings,
    );
  }

  /// Copies the files at risk into `.minesync/backup/<date>/` before
  /// overwriting them. A file of [mayFail] (skipped by the scan) that cannot
  /// be copied does not interrupt: it ends up in the returned list, and must
  /// not be overwritten.
  Future<(String?, List<String>)> _backup(List<String> paths, Set<String> mayFail) async {
    final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(':', '-').split('.').first;
    final dir = '${state.backupDir}${Platform.pathSeparator}$stamp';
    final failed = <String>[];
    for (final p in paths) {
      final dst = File(Platform.isWindows ? '$dir\\${p.replaceAll('/', r'\')}' : '$dir/$p');
      dst.parent.createSync(recursive: true);
      try {
        await File(_os(p)).copy(dst.path);
      } on FileSystemException {
        if (!mayFail.contains(p)) rethrow;
        failed.add(p);
      }
    }
    if (failed.length == paths.length) {
      // no copy: there is no backup to point to
      try {
        Directory(dir).deleteSync(recursive: true);
      } on FileSystemException {
        // an empty folder remains
      }
      return (null, failed);
    }
    return (dir, failed);
  }

  /// Where to find the bytes of a blob locally: chunks of large files already
  /// present (a region file changes by a few chunks between two generations)
  /// and whole files with the same content.
  Map<String, (String, int, int)> _localSources(Manifest local, ScanResult scan) {
    final out = <String, (String, int, int)>{};
    for (final e in local.files.entries) {
      final c = e.value.chunks;
      if (c == null) {
        out[e.value.h] = (_os(e.key), 0, e.value.size);
      } else {
        var off = 0;
        for (final k in c) {
          out[k.h] = (_os(e.key), off, k.size);
          off += k.size;
        }
      }
    }
    return out;
  }

  /// Rebuilds a file in a temporary next to the destination, verifying every
  /// blob and the hash of the whole, then renames it.
  Future<void> _writeFile(
    String rel,
    FileEntry e,
    Map<String, (String, int, int)> sources,
    CancelToken ct,
    void Function(int) progress,
  ) async {
    final target = _os(rel);
    final parent = File(target).parent;
    if (FileSystemEntity.typeSync(parent.path) == FileSystemEntityType.file) {
      parent.deleteSync(); // a local file in place of a hub folder
    }
    parent.createSync(recursive: true);
    if (FileSystemEntity.typeSync(target, followLinks: false) == FileSystemEntityType.directory) {
      Directory(target).deleteSync(recursive: true);
    }
    final tmp = tempPathFor(target);
    final out = await File(tmp).open(mode: FileMode.writeOnly);
    final whole = backend.newCtx();
    try {
      final parts = e.chunks ?? [Chunk(e.h, e.size)];
      for (final part in parts) {
        ct.check();
        final bytes = await _fetchPart(part, sources, progress);
        whole.update(bytes);
        await out.writeFrom(bytes);
      }
      final got = hex(whole.finish());
      if (got != e.h) {
        throw SyncException(
          SyncErrorKind.corruptDownload,
          path: rel,
          message: 'file hash mismatch',
        );
      }
      await out.flush();
      await out.close();
      await commitTemp(tmp, target);
    } catch (_) {
      try {
        await out.close();
      } on Object {
        // already closed
      }
      try {
        File(tmp).deleteSync();
      } on FileSystemException {
        // not there
      }
      rethrow;
    } finally {
      whole.dispose();
    }
  }

  /// Bytes of a blob: from the local copy if present and still valid,
  /// otherwise from the hub, verified against the hash in every case.
  Future<Uint8List> _fetchPart(
    Chunk part,
    Map<String, (String, int, int)> sources,
    void Function(int) progress,
  ) async {
    final src = sources[part.h];
    if (src != null && src.$3 == part.size) {
      try {
        final f = await File(src.$1).open();
        try {
          await f.setPosition(src.$2);
          final b = await f.read(part.size);
          if (b.length == part.size && sha256Hex(b) == part.h) {
            progress(b.length);
            return b;
          }
        } finally {
          await f.close();
        }
      } on FileSystemException {
        // gone or changed: download it
      }
    }
    return _retry(() async {
      final buf = BytesBuilder(copy: false);
      var reported = 0;
      await client.downloadBlob(
        part.h,
        buf.add,
        size: part.size,
        onProgress: (n) {
          reported += n;
          progress(n);
        },
      );
      final b = buf.takeBytes();
      if (b.length != part.size || sha256Hex(b) != part.h) {
        progress(-reported);
        throw SyncException(SyncErrorKind.corruptDownload, message: 'blob ${part.h} mismatch');
      }
      return b;
    });
  }

  void _pruneEmptyDirs(Exclusions ex) {
    bool prune(Directory d, String rel) {
      var empty = true;
      for (final e in d.listSync(followLinks: false)) {
        final name = e.path.substring(e.path.lastIndexOf(Platform.pathSeparator) + 1);
        final childRel = rel.isEmpty ? name : '$rel/$name';
        if (e is Directory &&
            !(rel.isEmpty && name.startsWith(reservedPrefix)) &&
            !ex.excludesDir(childRel)) {
          if (!prune(e, childRel)) empty = false;
        } else {
          empty = false;
        }
      }
      if (empty && rel.isNotEmpty) {
        try {
          d.deleteSync();
        } on FileSystemException {
          return false;
        }
      }
      return empty;
    }

    prune(Directory(root), '');
  }
}
