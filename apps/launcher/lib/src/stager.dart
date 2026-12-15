// App side of the update: checks the hub, downloads, verifies, extracts and
// puts the new version in "pending". It never touches the running version nor
// the current one: the switch happens at restart, done by the launcher.
//
// On the hub, under the base (usually <hub>/dl/):
//   update/<platform>/manifest.json      JSON (exact signed bytes)
//   update/<platform>/manifest.json.sig  base64 ed25519 signature of the above
//   update/<platform>/<archive.name>     tar.gz of the app
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'fsutil.dart';
import 'install.dart';
import 'manifest.dart';
import 'semver.dart';
import 'tar.dart';

const maxManifestSize = 1 << 20;
const maxArchiveSize = 1 << 30;

class UpdateException implements Exception {
  UpdateException(this.msg);
  final String msg;
  @override
  String toString() => msg;
}

class HashException extends UpdateException {
  HashException(super.msg);
}

enum UpdateOutcome { staged, notNewer, knownBad, alreadyStaged, busy }

/// Phase reached, for tests that kill the process midway: download (halfway
/// through the archive), extract (halfway through a file), commit (between
/// the folder rename and the state write). Not present in the product.
typedef StageHook = Future<void> Function(String phase);

final class UpdateHub {
  UpdateHub(Uri base, {HttpClient? http})
    : base = base.path.endsWith('/') ? base : base.replace(path: '${base.path}/'),
      _http = http ?? (HttpClient()..connectionTimeout = const Duration(seconds: 10));

  final Uri base;
  final HttpClient _http;

  Future<HttpClientResponse> _get(String path) async {
    final req = await _http.getUrl(base.resolve(path));
    final res = await req.close();
    if (res.statusCode != 200) {
      await res.drain<void>();
      throw UpdateException('hub: GET $path -> HTTP ${res.statusCode}');
    }
    return res;
  }

  /// Whole body with a cap on its size.
  Future<Uint8List> fetch(String path, int limit) async {
    final res = await _get(path);
    final b = BytesBuilder(copy: false);
    await for (final c in res.timeout(const Duration(seconds: 30))) {
      b.add(c);
      if (b.length > limit) throw UpdateException('hub: $path too large');
    }
    return b.takeBytes();
  }

  /// Manifest verified for [platform]: the signature is checked on the bytes
  /// received before any parse.
  Future<Manifest> manifest(String platform, String pubKey) async {
    final bytes = await fetch('update/$platform/manifest.json', maxManifestSize);
    final sig = utf8.decode(
      await fetch('update/$platform/manifest.json.sig', 4096),
      allowMalformed: true,
    );
    final m = await verifyManifest(bytes, sig, pubKey);
    if (m.platform != platform) throw SignatureException('platform ${m.platform} != $platform');
    return m;
  }

  /// Downloads to [dest] verifying size and SHA-256 while streaming.
  /// [onProgress] receives the bytes arrived and the declared total.
  Future<void> download(
    Manifest m,
    String dest, {
    StageHook? hook,
    void Function(int got, int total)? onProgress,
  }) async {
    if (m.archiveSize <= 0 || m.archiveSize > maxArchiveSize) {
      throw UpdateException('archive size');
    }
    final res = await _get('update/${m.platform}/${Uri.encodeComponent(m.archiveName)}');
    final out = await File(dest).open(mode: FileMode.writeOnly);
    final sink = _DigestSink();
    final hasher = sha256.startChunkedConversion(sink);
    var n = 0;
    var hooked = false;
    try {
      await for (final c in res.timeout(const Duration(seconds: 30))) {
        n += c.length;
        if (n > m.archiveSize) throw HashException('archive larger than declared');
        hasher.add(c);
        await out.writeFrom(c);
        onProgress?.call(n, m.archiveSize);
        if (hook != null && !hooked && n > m.archiveSize ~/ 2) {
          hooked = true;
          await out.flush();
          await hook('download');
        }
      }
      hasher.close();
      if (n != m.archiveSize) throw HashException('truncated archive ($n/${m.archiveSize})');
      if (sink.value.toString() != m.archiveSha256) {
        throw HashException('archive SHA-256 does not match');
      }
      await out.flush();
    } finally {
      await out.close();
    }
  }

  void close() => _http.close(force: true);
}

class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest d) => value = d;
  @override
  void close() {}
}

/// Normalizes an archive path and rejects anything that could escape the
/// destination folder (path traversal, absolute paths, Windows drives).
String safeRelPath(String name) {
  if (name.isEmpty ||
      name.startsWith('/') ||
      name.contains('\\') ||
      name.contains(':') ||
      name.contains('\x00')) {
    throw UpdateException('path not allowed: "$name"');
  }
  final parts = name.split('/').where((s) => s.isNotEmpty && s != '.').toList();
  if (parts.isEmpty || parts.contains('..')) {
    throw UpdateException('path not allowed: "$name"');
  }
  return parts.join('/');
}

/// Prepares the updates of an installation managed by the launcher.
final class Stager {
  Stager(
    this.inst,
    this.currentVersion,
    this.pubKey, {
    String? platform,
    this.log = _noLog,
    this.hook,
    this.onFound,
    this.onProgress,
  }) : platform = platform ?? currentPlatform();

  final Install inst;
  final String currentVersion;
  final String pubKey;
  final String platform;
  final void Function(String) log;
  final StageHook? hook;

  /// Valid new version found, before downloading it: the app can already
  /// announce it (the startup dialog does not wait for the whole download).
  final void Function(String version)? onFound;

  /// Download progress (bytes arrived, total).
  final void Function(int got, int total)? onProgress;

  static void _noLog(String _) {}

  /// Checks the hub under [base] and, if there is a valid newer version,
  /// prepares it as "pending". Throws SignatureException / HashException /
  /// UpdateException.
  Future<(UpdateOutcome, String)> checkAndStage(Uri base) async {
    final hub = UpdateHub(base);
    try {
      // The signature is verified before downloading anything else.
      final m = await hub.manifest(platform, pubKey);
      final v = m.version;
      if (m.kind != PackageKind.archive) {
        throw UpdateException('${m.kind.name} package in a folder install');
      }
      if (!isNewer(v, currentVersion)) {
        log('hub offers $v, I have $currentVersion: ignoring');
        return (UpdateOutcome.notNewer, v);
      }
      final st = await inst.withState((s) async => s);
      if (st.bad.contains(v)) {
        log('$v already failed in the past: ignoring');
        return (UpdateOutcome.knownBad, v);
      }
      if (st.pending == v) return (UpdateOutcome.alreadyStaged, v);

      final lock = await inst.tryUpdateLock();
      if (lock == null) return (UpdateOutcome.busy, v);
      onFound?.call(v);
      try {
        await _stage(hub, m);
        return (UpdateOutcome.staged, v);
      } finally {
        await lock.close();
      }
    } finally {
      hub.close();
    }
  }

  Future<void> _stage(UpdateHub hub, Manifest m) async {
    final v = m.version;
    if (SemVer.tryParse(v) == null) throw UpdateException('version is not semver');
    // Leftovers of interrupted attempts (kill, blackout): start from zero.
    await rmrf(inst.downloadsDir);
    await Directory(inst.downloadsDir).create(recursive: true);
    final partial = '${inst.versionDir(v)}.partial';
    await rmrf(partial);

    final dl = p.join(inst.downloadsDir, 'update.tar.gz.part');
    log('downloading ${m.archiveName} (${m.archiveSize} bytes)');
    try {
      await hub.download(m, dl, hook: hook, onProgress: onProgress);
    } catch (_) {
      await rmrf(inst.downloadsDir);
      rethrow;
    }

    log('extracting to ${p.basename(partial)}');
    try {
      await _extract(m, dl, partial);
    } catch (_) {
      await rmrf(partial);
      await rmrf(inst.downloadsDir);
      rethrow;
    }
    // Copy of the manifest into the version: the launcher reads the
    // entrypoint from it.
    await writeAtomic(p.join(partial, versionManifestName), m.encode());
    fsyncDir(partial);

    // A final folder not referenced by the state is a leftover (kill between
    // rename and state commit): we redo it.
    // Check and rename under the state lock: a launcher adopting versions
    // in the meantime must not see a folder that is about to be replaced.
    final finalDir = inst.versionDir(v);
    await inst.withState((s) async {
      if (s.current == v || s.previous == v) throw UpdateException('$v is already installed');
      await rmrf(finalDir);
      await renameRetry(partial, finalDir, dir: true); // commit 1: complete folder
      fsyncDir(inst.versionsDir);
    });
    await hook?.call('commit');
    await inst.withState((s) async {
      s.pending = v;
      s.pendingAttempts = 0;
      await inst.writeState(s); // commit 2: the launcher will try it at restart
    });
    await rmrf(inst.downloadsDir);
    log('$v ready, will start at restart');
  }

  Future<void> _extract(Manifest m, String archive, String dest) async {
    final want = <String, ManifestFile>{};
    final lower = <String>{};
    for (final f in m.files) {
      final rel = safeRelPath(f.path);
      // On Windows/macOS the filesystem usually ignores case: two entries
      // differing only in that would overwrite each other.
      if (!lower.add(rel.toLowerCase())) throw UpdateException('duplicate entry: $rel');
      if (rel == versionManifestName) throw UpdateException('reserved entry: $rel');
      if (f.isLink && Platform.isWindows) {
        throw UpdateException('symlinks not supported on Windows');
      }
      want[rel] = f;
    }
    final links = <String>{};
    final seen = <String>{};
    await Directory(dest).create(recursive: true);
    final reader = TarReader(File(archive).openRead().transform(gzip.decoder));
    try {
      var count = 0;
      while (true) {
        final h = await reader.next();
        if (h == null) break;
        if (h.type == TarType.dir) continue; // folders create themselves
        final rel = safeRelPath(h.path);
        final mf = want[rel];
        if (mf == null) throw UpdateException('entry not in the manifest: $rel');
        if (!seen.add(rel)) throw UpdateException('repeated entry: $rel');
        // No writes "through" a symlink extracted earlier.
        for (final l in links) {
          if (rel.startsWith('$l/')) throw UpdateException('entry under a symlink: $rel');
        }
        final out = p.joinAll([dest, ...rel.split('/')]);
        await Directory(p.dirname(out)).create(recursive: true);
        if (h.type == TarType.symlink) {
          if (!mf.isLink || h.linkTarget != mf.link) {
            throw UpdateException('symlink differs from the manifest: $rel');
          }
          final t = h.linkTarget!;
          final resolved = p.posix.normalize(p.posix.join(p.posix.dirname(rel), t));
          if (t.startsWith('/') || resolved == '..' || resolved.startsWith('../')) {
            throw UpdateException('symlink outside the tree: $rel -> $t');
          }
          await Link(out).create(t);
          links.add(rel);
        } else {
          if (mf.isLink || h.size != mf.size) {
            throw UpdateException('size differs from the manifest: $rel');
          }
          final raf = await File(out).open(mode: FileMode.writeOnly);
          final sink = _DigestSink();
          final hasher = sha256.startChunkedConversion(sink);
          try {
            await reader.readData(h, (c) async {
              hasher.add(c);
              await raf.writeFrom(c);
            });
            hasher.close();
            await raf.flush();
          } finally {
            await raf.close();
          }
          if (sink.value.toString() != mf.sha256) {
            throw HashException('SHA-256 differs from the manifest: $rel');
          }
          chmodPosix(out, mf.mode & 0x1ff);
        }
        if (++count == (want.length ~/ 2).clamp(1, 1 << 30)) await hook?.call('extract');
      }
    } on TarFormatException catch (e) {
      // valid gzip (the archive hash was already verified) but broken tar
      throw UpdateException('$e');
    } finally {
      await reader.cancel();
    }
    final missing = want.keys.where((k) => !seen.contains(k)).toList();
    if (missing.isNotEmpty) {
      throw UpdateException('missing from the package: ${missing.take(5).join(', ')}');
    }
  }
}
