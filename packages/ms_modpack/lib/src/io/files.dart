// Files of the server folder: jar hashes, reading and writing of
// minesync-pack.json, hash-verified downloads and applying an install plan
// (first everything is downloaded and verified in a temporary folder
// excluded from sync, then moved).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:ms_core/ms_core.dart' show renameRetrying;
import 'package:ms_minecraft/ms_minecraft.dart'
    show BytesSource, ZipArchive, readModMeta, satisfiesVersion;
import 'package:ms_protocol/ms_protocol.dart' show Loader, checkPath;
import 'package:ms_protocol/shared.dart' show packFileName;
import 'package:path/path.dart' as p;

import '../http.dart';
import '../install_plan.dart';
import '../mrpack.dart';
import '../pack.dart';
import 'transport.dart';

/// Temporary download folder inside the server root: it starts with
/// `.minesync`, so the system exclusions never sync it.
const String modpackTmpDir = '.minesync-modpack.tmp';

/// Absolute path of the relative file [rel] (with "/") inside [root];
/// [ArgumentError] if [rel] is not a valid path for ms_protocol.
String insideRoot(String root, String rel) {
  final bad = checkPath(rel);
  if (bad != null && !(bad.name == 'reservedPrefix' && rel.startsWith('$modpackTmpDir/'))) {
    throw ArgumentError.value(rel, 'rel', 'invalid path (${bad.name})');
  }
  final out = p.normalize(p.join(root, p.joinAll(rel.split('/'))));
  if (!p.isWithin(p.normalize(root), out)) {
    throw ArgumentError.value(rel, 'rel', 'outside the root');
  }
  return out;
}

/// SHA-1, SHA-512 and size of a file, streamed.
Future<LocalFile> hashFile(String path, {required String relPath}) async {
  final s1 = _Sink(), s512 = _Sink();
  final c1 = crypto.sha1.startChunkedConversion(s1);
  final c512 = crypto.sha512.startChunkedConversion(s512);
  var size = 0;
  await for (final chunk in File(path).openRead()) {
    c1.add(chunk);
    c512.add(chunk);
    size += chunk.length;
  }
  c1.close();
  c512.close();
  return LocalFile(path: relPath, size: size, sha1: '${s1.value}', sha512: '${s512.value}');
}

final class _Sink implements Sink<crypto.Digest> {
  crypto.Digest? value;
  @override
  void add(crypto.Digest d) => value = d;
  @override
  void close() {}
}

/// The jars the pack should know ([isModLocation]): `mods/*.jar` and
/// `client-overrides/mods/*.jar`, even disabled, with their hashes.
Future<List<LocalFile>> scanModFiles(String root) async {
  final out = <LocalFile>[];
  for (final dir in const ['mods', '$clientOverridesDir/mods']) {
    final d = Directory(p.joinAll([root, ...dir.split('/')]));
    if (!await d.exists()) continue;
    await for (final e in d.list(followLinks: false)) {
      if (e is! File) continue;
      final rel = '$dir/${p.basename(e.path)}';
      if (!isModLocation(rel)) continue;
      out.add(await hashFile(e.path, relPath: rel));
    }
  }
  out.sort((a, b) => a.path.compareTo(b.path));
  return out;
}

/// [scanModFiles] in a separate isolate: hundreds of MB of jars to read and
/// hash do not contend for the UI thread.
Future<List<LocalFile>> scanModFilesIsolated(String root) =>
    Isolate.run(() => scanModFiles(root), debugName: 'scan mods');

/// The pack of folder [root]; null if there is no file.
/// [FormatException] if it exists but is invalid.
Future<Pack?> readPackFile(String root) async {
  final f = File(p.join(root, packFileName));
  try {
    return Pack.decode(await f.readAsString());
  } on PathNotFoundException {
    return null;
  }
}

/// Writes [pack] in [root] atomically (temporary file and rename).
Future<void> writePackFile(String root, Pack pack) =>
    writeFileAtomic(p.join(root, packFileName), pack.encodeBytes());

/// Atomic write of a file.
Future<void> writeFileAtomic(String path, List<int> bytes) async {
  await Directory(p.dirname(path)).create(recursive: true);
  final tmp = File('$path.minesyncpart');
  await tmp.writeAsBytes(bytes, flush: true);
  await renameRetrying(tmp, path);
}

/// The downloaded bytes are not the expected ones.
final class HashMismatch implements Exception {
  const HashMismatch(this.url, this.expected, this.actual);
  final String url;
  final String expected;
  final String actual;
  @override
  String toString() => 'HashMismatch($url: expected $expected, received $actual)';
}

/// Download failed (HTTP non-2xx or network), with the last error.
final class DownloadFailed implements Exception {
  const DownloadFailed(this.urls, this.cause);
  final List<String> urls;
  final Object cause;
  @override
  String toString() => 'DownloadFailed(${urls.join(', ')}): $cause';
}

/// Entry point of the [Downloader.isolated] isolate: downloads with its own
/// transport and answers with progress `(received, total)`, `('ok', file)`
/// or `('err', error, stack)`.
Future<void> _isolateDownload(
  (SendPort, List<String>, String, String?, String?, String?, int?, String, int) a,
) async {
  final (send, urls, dest, sha1, sha512, sha256, size, ua, max) = a;
  final d = Downloader(IoHttpTransport(), userAgent: ua, maxBytes: max);
  try {
    final f = await d.download(
      urls,
      dest,
      sha1: sha1,
      sha512: sha512,
      sha256: sha256,
      size: size,
      onProgress: (r, t) => send.send((r, t)),
    );
    send.send(('ok', f));
  } on HashMismatch catch (e, st) {
    send.send(('err', e, '$st'));
  } on Object catch (e, st) {
    // the cause may not be sendable between isolates: pass it as text
    final cause = e is DownloadFailed ? e.cause : e;
    send.send(('err', DownloadFailed(urls, '$cause'), '$st'));
  }
}

/// Downloads files verifying them: the given hashes must match, otherwise
/// the file does not stay.
final class Downloader {
  Downloader(this.transport, {required this.userAgent, this.maxBytes = 2 << 30}) : isolated = false;

  /// Each download runs in a separate isolate with its own [IoHttpTransport]:
  /// network, hash and disk do not contend for the UI thread (which with
  /// animations and rebuilds would leave the download few KB per frame).
  Downloader.isolated({required this.userAgent, this.maxBytes = 2 << 30})
    : transport = IoHttpTransport(),
      isolated = true;

  final HttpTransport transport;
  final String userAgent;

  /// True if downloads run in a separate isolate.
  final bool isolated;

  /// Cap on a single file.
  final int maxBytes;

  /// Downloads from [urls] (in order, the first that succeeds) into [dest].
  /// Verifies [size], [sha1], [sha512] and [sha256] when given.
  /// Returns the computed hashes. Throws [HashMismatch] (the wrong file is
  /// removed) or [DownloadFailed].
  Future<LocalFile> download(
    List<String> urls,
    String dest, {
    String? sha1,
    String? sha512,
    String? sha256,
    int? size,
    void Function(int received, int? total)? onProgress,
  }) async {
    if (isolated) return _inIsolate(urls, dest, sha1, sha512, sha256, size, onProgress);
    Object? last;
    for (final u in urls) {
      try {
        return await _one(Uri.parse(u), dest, sha1, sha512, sha256, size, onProgress);
      } on HashMismatch {
        rethrow;
      } on Object catch (e) {
        last = e;
      }
    }
    throw DownloadFailed(urls, last ?? 'no URL');
  }

  Future<LocalFile> _inIsolate(
    List<String> urls,
    String dest,
    String? sha1,
    String? sha512,
    String? sha256,
    int? size,
    void Function(int, int?)? onProgress,
  ) async {
    final port = ReceivePort();
    final out = Completer<LocalFile>();
    port.listen((m) {
      switch (m) {
        case (final int r, final int? t):
          onProgress?.call(r, t);
        case ('ok', final LocalFile f):
          if (!out.isCompleted) out.complete(f);
        case ('err', final Object e, final String st):
          if (!out.isCompleted) out.completeError(e, StackTrace.fromString(st));
        case [final Object? e, final Object? st]:
          // unhandled isolate error (onError)
          if (!out.isCompleted) out.completeError(DownloadFailed(urls, '$e\n$st'));
        case null:
          // the isolate exited (onExit) without answering
          if (!out.isCompleted) out.completeError(DownloadFailed(urls, 'isolate exited'));
      }
    });
    try {
      await Isolate.spawn(
        _isolateDownload,
        (port.sendPort, urls, dest, sha1, sha512, sha256, size, userAgent, maxBytes),
        onError: port.sendPort,
        onExit: port.sendPort,
        debugName: 'download',
      );
      return await out.future;
    } finally {
      port.close();
    }
  }

  Future<LocalFile> _one(
    Uri url,
    String dest,
    String? sha1,
    String? sha512,
    String? sha256,
    int? size,
    void Function(int, int?)? onProgress,
  ) async {
    final res = await transport.send(HttpReq('GET', url, headers: {'User-Agent': userAgent}));
    if (!res.ok) {
      await res.drain();
      throw DownloadFailed([url.toString()], 'HTTP ${res.status}');
    }
    await Directory(p.dirname(dest)).create(recursive: true);
    final part = File('$dest.minesyncpart');
    final sink = part.openWrite();
    final s1 = _Sink(), s512 = _Sink(), s256 = _Sink();
    final c1 = crypto.sha1.startChunkedConversion(s1);
    final c512 = crypto.sha512.startChunkedConversion(s512);
    final c256 = crypto.sha256.startChunkedConversion(s256);
    var n = 0;
    final total = size ?? res.contentLength;
    // progress at most every 100 ms: chunks are a few KB and a UI update
    // for each one slows the download down 100 times
    final tick = Stopwatch()..start();
    try {
      await for (final chunk in res.body) {
        n += chunk.length;
        if (n > maxBytes || (size != null && n > size)) {
          throw HashMismatch(url.toString(), 'size ${size ?? maxBytes}', 'more bytes');
        }
        c1.add(chunk);
        c512.add(chunk);
        c256.add(chunk);
        sink.add(chunk);
        if (onProgress != null && tick.elapsedMilliseconds >= 100) {
          tick.reset();
          onProgress(n, total);
        }
      }
      onProgress?.call(n, total);
      await sink.flush();
      await sink.close();
    } catch (_) {
      await sink.close().catchError((Object _) {});
      await part.delete().catchError((Object _) => part);
      rethrow;
    }
    c1.close();
    c512.close();
    c256.close();
    final got1 = '${s1.value}', got512 = '${s512.value}', got256 = '${s256.value}';
    String? bad;
    if (size != null && n != size) bad = 'size $size≠$n';
    if (sha1 != null && sha1.toLowerCase() != got1) bad = 'sha1 $sha1≠$got1';
    if (sha512 != null && sha512.toLowerCase() != got512) bad = 'sha512';
    if (sha256 != null && sha256.toLowerCase() != got256) bad = 'sha256 $sha256≠$got256';
    if (bad != null) {
      await part.delete().catchError((Object _) => part);
      throw HashMismatch(url.toString(), bad, got1);
    }
    await renameRetrying(part, dest);
    return LocalFile(path: dest, size: n, sha1: got1, sha512: got512);
  }

  /// Body of [url] in memory (small metadata: Mojang manifest, loader
  /// lists). [sha1] if the source provides it.
  Future<Uint8List> fetch(String url, {String? sha1, int max = 16 << 20}) async {
    final u = Uri.parse(url);
    final HttpRes res;
    try {
      res = await transport.send(HttpReq('GET', u, headers: {'User-Agent': userAgent}));
    } on HttpUnavailable catch (e) {
      throw DownloadFailed([url], e);
    }
    if (!res.ok) {
      await res.drain();
      throw DownloadFailed([url], 'HTTP ${res.status}');
    }
    final b = await res.readAll(max: max);
    if (sha1 != null) {
      final got = crypto.sha1.convert(b).toString();
      if (got != sha1.toLowerCase()) throw HashMismatch(url, sha1, got);
    }
    return b;
  }

  /// JSON of [url].
  Future<Object?> fetchJson(String url, {String? sha1}) async {
    final b = await fetch(url, sha1: sha1);
    try {
      return jsonDecode(utf8.decode(b));
    } on FormatException catch (e) {
      throw DownloadFailed([url], 'invalid JSON: ${e.message}');
    }
  }
}

/// A downloaded mod that the server cannot load: it asks for a version of
/// [what] (`fabricloader`, `quilt_loader` or `minecraft`) [required] and the
/// pack has [present].
final class ModIncompat {
  const ModIncompat(this.mod, this.what, this.required, this.present);
  final PackMod mod;
  final String what;
  final String required;
  final String present;
}

/// Downloaded mods incompatible with the server: nothing changed in the
/// folder.
final class ModsIncompatible implements Exception {
  const ModsIncompatible(this.mods);
  final List<ModIncompat> mods;

  @override
  String toString() =>
      'ModsIncompatible(${[for (final m in mods) '${m.mod.file}: ${m.what} ${m.required} (${m.present})'].join(', ')})';
}

/// Checks the downloaded jar [jar] of [mod] against the loader and Minecraft
/// of [pack] (Fabric and Quilt only: their dependencies state the versions).
/// null if fine or if it cannot be told.
Future<ModIncompat?> checkJarCompat(Pack pack, PackMod mod, File jar) async {
  if (pack.loader != Loader.fabric && pack.loader != Loader.quilt) return null;
  final ZipArchive? zip;
  try {
    zip = await ZipArchive.open(BytesSource(await jar.readAsBytes()));
  } on Object {
    return null;
  }
  if (zip == null) return null;
  final meta = await readModMeta(zip).catchError((Object _) => null);
  if (meta == null || meta.loader != pack.loader) return null;
  final lv = pack.loaderVersion, need = meta.loaderVersion;
  if (lv != null && need != null && satisfiesVersion(lv, need) == false) {
    return ModIncompat(
      mod,
      pack.loader == Loader.fabric ? 'fabricloader' : 'quilt_loader',
      need,
      lv,
    );
  }
  final mcNeed = meta.mcVersion;
  if (mcNeed != null && satisfiesVersion(pack.mcVersion, mcNeed) == false) {
    return ModIncompat(mod, 'minecraft', mcNeed, pack.mcVersion);
  }
  return null;
}

/// Result of applying a plan.
final class ApplyResult {
  const ApplyResult({
    required this.downloaded,
    required this.moved,
    required this.deleted,
    required this.bytes,
  });
  final int downloaded;
  final int moved;
  final int deleted;
  final int bytes;
}

/// Applies [plan] in folder [root]: downloads and verifies everything in
/// [modpackTmpDir]; if a download fails, or a downloaded mod asks for a
/// loader or a Minecraft different from the server's ([ModsIncompatible]),
/// it touches nothing in the folder (throws the error). Then it deletes,
/// moves, puts the new files and writes minesync-pack.json ([writePack]);
/// if any of these fails, the ones done are undone and the error is thrown.
/// The mods in [InstallPlan.unavailable] cannot be installed: the caller
/// shows them first.
Future<ApplyResult> applyInstallPlan(
  String root,
  InstallPlan plan,
  Downloader dl, {
  bool writePack = true,
  void Function(InstallDownload d, int received, int? total)? onProgress,
}) async {
  final tmp = Directory(p.join(root, modpackTmpDir));
  await tmp.create(recursive: true);
  final ready = <(File, String)>[];
  var bytes = 0;
  try {
    for (final (i, d) in plan.downloads.indexed) {
      final dest = p.join(tmp.path, '$i-${d.mod.file}');
      final f = await dl.download(
        d.mod.downloads,
        dest,
        sha1: d.mod.sha1,
        sha512: d.mod.sha512,
        size: d.mod.size,
        onProgress: onProgress == null ? null : (r, t) => onProgress(d, r, t),
      );
      bytes += f.size;
      ready.add((File(dest), d.location));
    }
    final bad = <ModIncompat>[];
    for (final (i, d) in plan.downloads.indexed) {
      final x = await checkJarCompat(plan.pack, d.mod, ready[i].$1);
      if (x != null) bad.add(x);
    }
    if (bad.isNotEmpty) throw ModsIncompatible(bad);
    // The folder changes only from here on, and all at once or not at all:
    // a file that goes away is first moved into the temporary folder (a
    // rename, like the moves and the new files), and every rename is
    // recorded. If one fails (on Windows a jar held open by a running server
    // or by Defender, after the retries) or the pack file cannot be written,
    // the renames done so far are undone in reverse order and the folder is
    // as it was. Before, a failed deletion left the old jars half removed
    // and nothing new in place. Removed files are really deleted with the
    // temporary folder, at the end.
    final removed = p.join(tmp.path, 'removed');
    final done = <(String, String)>[];
    Future<void> move(String from, String to) async {
      await Directory(p.dirname(to)).create(recursive: true);
      await renameRetrying(File(from), to);
      done.add((from, to));
    }

    try {
      for (final (i, rel) in plan.deletes.indexed) {
        final f = insideRoot(root, rel);
        if (await File(f).exists()) await move(f, p.join(removed, '$i'));
      }
      for (final m in plan.moves) {
        await move(insideRoot(root, m.from), insideRoot(root, m.to));
      }
      for (final (f, rel) in ready) {
        await move(f.path, insideRoot(root, rel));
      }
      if (writePack) await writePackFile(root, plan.pack);
    } catch (_) {
      for (final (from, to) in done.reversed) {
        try {
          await renameRetrying(File(to), from);
        } on FileSystemException {
          // stays where it is: nothing better to do
        }
      }
      rethrow;
    }
  } finally {
    await tmp.delete(recursive: true).catchError((Object _) => tmp);
  }
  return ApplyResult(
    downloaded: ready.length,
    moved: plan.moves.length,
    deleted: plan.deletes.length,
    bytes: bytes,
  );
}

/// Writes the overrides of an imported `.mrpack` into [root] (paths already
/// validated by the import; rechecked here).
Future<void> writeImportFiles(String root, MrpackImport imp) async {
  for (final f in imp.files) {
    await writeFileAtomic(insideRoot(root, f.path), f.bytes);
  }
}

/// Reads a `.mrpack` from disk (see [readMrpack]).
Future<MrpackImport> readMrpackFile(String path, {int maxBytes = 1 << 30, String? name}) async {
  final f = File(path);
  if (await f.length() > maxBytes) throw const MrpackError('tooLarge');
  return readMrpack(await f.readAsBytes(), maxBytes: maxBytes, name: name);
}

/// All the files of [root] (relative paths with "/"), skipping MineSync's
/// state folders: they are needed by [planClientPack].
Future<List<String>> listServerFiles(String root) async {
  final out = <String>[];
  final base = p.normalize(root);
  await for (final e in Directory(base).list(recursive: true, followLinks: false)) {
    if (e is! File) continue;
    final rel = p.split(p.relative(e.path, from: base)).join('/');
    if (rel.startsWith('.minesync')) continue;
    out.add(rel);
  }
  out.sort();
  return out;
}

/// Exports the players' package of [root] to [outPath] (`.mrpack`).
/// [chosenOptional]: the optional ones chosen on this PC (see
/// [planClientPack]).
Future<ClientPackPlan> exportClientMrpack(
  String root,
  Pack pack,
  String outPath, {
  required String versionId,
  String? name,
  Set<String>? chosenOptional,
}) async {
  final plan = planClientPack(
    pack,
    await listServerFiles(root),
    versionId: versionId,
    name: name,
    chosenOptional: chosenOptional,
  );
  final bytes = <String, Uint8List>{};
  for (final e in plan.overrides) {
    bytes[e.serverPath] = await File(insideRoot(root, e.serverPath)).readAsBytes();
  }
  await writeFileAtomic(outPath, writeMrpack(plan, (s) => bytes[s]));
  return plan;
}
