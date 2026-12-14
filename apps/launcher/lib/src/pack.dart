// Preparation of a signed release: tar.gz of the app folder, manifest with
// every file (size, sha256, permissions or symlink target) and ed25519
// signature of the manifest's exact bytes. Used by the release tool and the
// tests.
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'install.dart';
import 'manifest.dart';
import 'tar.dart';

/// Packs [src] and publishes archive, manifest.json and manifest.json.sig in
/// `<out>/update/<platform>/`, signed with the seed [seedB64].
Future<Manifest> packRelease({
  required String seedB64,
  required String version,
  required String platform,
  required String entrypoint,
  required String src,
  required String out,
  String? launcher,
}) async {
  final entries = <TarEntryIn>[];
  final files = <ManifestFile>[];
  final list = await Directory(src).list(recursive: true, followLinks: false).toList();
  list.sort((a, b) => a.path.compareTo(b.path));
  for (final e in list) {
    final rel = p.split(p.relative(e.path, from: src)).join('/');
    if (rel == versionManifestName) continue;
    if (e is Link) {
      final t = await e.target();
      entries.add(TarEntryIn.link(rel, t));
      files.add(ManifestFile(rel, 0, '', 511, t));
    } else if (e is File) {
      final data = await e.readAsBytes();
      // Windows has no POSIX permissions: 0755 is written for everyone.
      final mode = Platform.isWindows ? 493 : (await e.stat()).mode & 0x1ff;
      entries.add(TarEntryIn.file(rel, data, mode: mode));
      files.add(ManifestFile(rel, data.length, sha256.convert(data).toString(), mode, null));
    }
  }
  final tgz = Uint8List.fromList(GZipCodec(level: 6).encode(buildTar(entries)));
  final name = 'minesync-$version-$platform.tar.gz';
  final m = Manifest(
    version: version,
    platform: platform,
    kind: PackageKind.archive,
    archiveName: name,
    archiveSize: tgz.length,
    archiveSha256: sha256.convert(tgz).toString(),
    entrypoint: entrypoint,
    launcher: launcher,
    files: files,
  );
  final dir = p.join(out, 'update', platform);
  await Directory(dir).create(recursive: true);
  await File(p.join(dir, name)).writeAsBytes(tgz, flush: true);
  await writeSignedManifest(dir, m.encode(), seedB64);
  return m;
}

/// Writes manifest.json and its signature (manifest.json.sig) in [dir].
Future<void> writeSignedManifest(String dir, Uint8List bytes, String seedB64) async {
  await File(p.join(dir, 'manifest.json')).writeAsBytes(bytes, flush: true);
  final sig = await signBytes(bytes, seedB64);
  await File(p.join(dir, 'manifest.json.sig')).writeAsString('$sig\n', flush: true);
}
