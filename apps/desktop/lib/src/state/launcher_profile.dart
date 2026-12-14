// MineSync profile in the official Minecraft launcher: an entry in
// `launcher_profiles.json` with its own game folder
// (`<.minecraft>/minesync/<server>`), the loader version in
// `versions/<id>/<id>.json` (Fabric and Quilt) and the player-side mods
// copied into that folder. Before touching the file, a copy is made next
// to it. The other profiles and the other keys in the file stay as they are.
import 'dart:convert';
import 'dart:io';

import 'package:ms_modpack/io.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:path/path.dart' as p;

/// Name of the official launcher's profiles file.
const launcherProfilesFile = 'launcher_profiles.json';

/// File, in the profile's game folder, listing the files MineSync placed
/// (so the ones the new pack no longer has can be removed).
const launcherPlacedFile = '.minesync-files.json';

/// Why the profile cannot be created.
final class LauncherProfileError implements Exception {
  const LauncherProfileError(this.reason, [this.detail]);

  /// `noLauncher` (folder or profiles file missing), `badProfiles`
  /// (unreadable file), `unsupportedLoader` (Forge and NeoForge: their
  /// installer is needed), `download` (loader version or mods).
  final String reason;
  final Object? detail;

  @override
  String toString() => 'LauncherProfileError($reason${detail == null ? '' : ': $detail'})';
}

/// What [createLauncherProfile] wrote.
final class LauncherProfileResult {
  const LauncherProfileResult({
    required this.profileKey,
    required this.versionId,
    required this.gameDir,
    required this.backup,
    required this.files,
  });

  /// Key in `profiles` (`minesync-<server>`).
  final String profileKey;

  /// The profile's `lastVersionId`.
  final String versionId;
  final String gameDir;

  /// Copy of the profiles file made before changing it.
  final String backup;

  /// Files placed in the game folder.
  final int files;
}

/// Launcher version id for the pack's loader (the one the official Fabric
/// and Quilt installers write).
String launcherVersionId(Pack pack) => switch (pack.loader) {
  Loader.vanilla => pack.mcVersion,
  Loader.fabric => 'fabric-loader-${pack.loaderVersion}-${pack.mcVersion}',
  Loader.quilt => 'quilt-loader-${pack.loaderVersion}-${pack.mcVersion}',
  _ => throw const LauncherProfileError('unsupportedLoader'),
};

/// URL of the loader's version JSON for the launcher (null for vanilla: the
/// launcher downloads it by itself).
String? launcherVersionJsonUrl(Pack pack) {
  final mc = Uri.encodeComponent(pack.mcVersion);
  final lv = Uri.encodeComponent(pack.loaderVersion ?? '');
  return switch (pack.loader) {
    Loader.vanilla => null,
    Loader.fabric => 'https://meta.fabricmc.net/v2/versions/loader/$mc/$lv/profile/json',
    Loader.quilt => 'https://meta.quiltmc.org/v3/versions/loader/$mc/$lv/profile/json',
    _ => throw const LauncherProfileError('unsupportedLoader'),
  };
}

/// Creates or updates the `minesync-<spaceId>` profile in the launcher at
/// [launcherDir]: backup of the profiles file, loader JSON, pack mods in
/// `<launcherDir>/minesync/<spaceId>`.
/// [plan] is the players' pack; [serverRoot] is the server folder the
/// overrides are copied from.
Future<LauncherProfileResult> createLauncherProfile({
  required String launcherDir,
  required String spaceId,
  required String displayName,
  required ClientPackPlan plan,
  required String serverRoot,
  required Downloader dl,
  required DateTime now,
}) async {
  final profiles = File(p.join(launcherDir, launcherProfilesFile));
  if (!profiles.existsSync()) throw const LauncherProfileError('noLauncher');
  final pack = plan.pack;
  final versionId = launcherVersionId(pack);
  final Map<String, Object?> json;
  try {
    final j = jsonDecode(await profiles.readAsString());
    if (j is! Map<String, Object?>) throw const FormatException('not an object');
    json = j;
  } on FormatException catch (e) {
    throw LauncherProfileError('badProfiles', e);
  }

  // 1. loader version (before touching any launcher file)
  final url = launcherVersionJsonUrl(pack);
  List<int>? versionJson;
  if (url != null) {
    try {
      final v = await dl.fetchJson(url);
      if (v is! Map<String, Object?>) throw const FormatException('invalid JSON');
      versionJson = utf8.encode(jsonEncode({...v, 'id': versionId}));
    } on Object catch (e) {
      throw LauncherProfileError('download', e);
    }
  }

  // 2. mods in the game folder, downloaded and verified in a temporary
  // folder; then the ones placed last time are replaced
  final gameDir = p.join(launcherDir, 'minesync', spaceId);
  final tmp = Directory(p.join(gameDir, modpackTmpDir));
  await tmp.create(recursive: true);
  final ready = <(String, String)>[]; // (temporary, relative)
  try {
    for (final (i, f) in plan.index.files.indexed) {
      final dest = p.join(tmp.path, '$i');
      await dl.download(f.downloads, dest, sha1: f.sha1, sha512: f.sha512, size: f.size);
      ready.add((dest, f.path));
    }
    for (final (i, e) in plan.overrides.indexed) {
      // overrides/x and client-overrides/x end up in x
      final rel = e.zipPath.substring(e.zipPath.indexOf('/') + 1);
      final dest = p.join(tmp.path, 'o$i');
      await File(insideRoot(serverRoot, e.serverPath)).copy(dest);
      ready.add((dest, rel));
    }
  } on Object catch (e) {
    await tmp.delete(recursive: true).catchError((Object _) => tmp);
    throw LauncherProfileError('download', e);
  }
  final placedFile = File(p.join(gameDir, launcherPlacedFile));
  final before = <String>{};
  if (placedFile.existsSync()) {
    try {
      before.addAll(
        (jsonDecode(placedFile.readAsStringSync()) as List<Object?>).whereType<String>(),
      );
    } on Object {
      // damaged file: nothing is removed
    }
  }
  final placed = {for (final r in ready) r.$2};
  for (final rel in before.difference(placed)) {
    final f = File(insideRoot(gameDir, rel));
    if (f.existsSync()) await f.delete();
  }
  for (final (src, rel) in ready) {
    final to = insideRoot(gameDir, rel);
    await Directory(p.dirname(to)).create(recursive: true);
    await File(src).rename(to);
  }
  await tmp.delete(recursive: true).catchError((Object _) => tmp);
  await writeFileAtomic(placedFile.path, utf8.encode(jsonEncode(placed.toList()..sort())));

  // 3. loader version JSON
  if (versionJson != null) {
    await writeFileAtomic(
      p.join(launcherDir, 'versions', versionId, '$versionId.json'),
      versionJson,
    );
  }

  // 4. backup and profile
  final stamp = now.toUtc().toIso8601String().replaceAll(RegExp('[^0-9]'), '').substring(0, 14);
  final backup = '${profiles.path}.minesync-$stamp.bak';
  await profiles.copy(backup);
  final key = 'minesync-$spaceId';
  final all = json['profiles'] is Map<String, Object?>
      ? Map<String, Object?>.of(json['profiles']! as Map<String, Object?>)
      : <String, Object?>{};
  final old = all[key] is Map<String, Object?>
      ? all[key]! as Map<String, Object?>
      : const <String, Object?>{};
  final iso = now.toUtc().toIso8601String();
  all[key] = {
    ...old,
    'name': 'MineSync ($displayName)',
    'type': 'custom',
    'icon': old['icon'] ?? 'Grass',
    'lastVersionId': versionId,
    'gameDir': gameDir,
    'created': old['created'] ?? iso,
    'lastUsed': old['lastUsed'] ?? iso,
  };
  json['profiles'] = all;
  await writeFileAtomic(
    profiles.path,
    utf8.encode('${const JsonEncoder.withIndent('  ').convert(json)}\n'),
  );
  return LauncherProfileResult(
    profileKey: key,
    versionId: versionId,
    gameDir: gameDir,
    backup: backup,
    files: ready.length,
  );
}
