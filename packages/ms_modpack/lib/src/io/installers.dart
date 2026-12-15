// Server installation (vanilla, Fabric, Quilt, NeoForge, Forge) from
// official sources: Mojang version manifest (piston-meta), Fabric and Quilt
// meta API, NeoForge and Forge maven. Downloads are verified by hash where
// the source provides it (Mojang: SHA-1 of the version JSON and of the jar;
// maven: the .sha1 file next to it). The Quilt, NeoForge and Forge
// installers run with the Java chosen by the caller (ms_minecraft: pickJava
// with requiredJava). The EULA is written only if
// [ServerInstallRequest.acceptEula] is true, i.e. after the user's explicit
// click. Everything starts from a user action; tests use fakes only.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ms_minecraft/ms_minecraft.dart' show acceptEula;
import 'package:ms_protocol/ms_protocol.dart' show Loader;
import 'package:path/path.dart' as p;

import 'files.dart';

/// Mojang version manifest.
const String mojangManifestUrl = 'https://piston-meta.mojang.com/mc/game/version_manifest_v2.json';
const String fabricMeta = 'https://meta.fabricmc.net/v2';
const String quiltMeta = 'https://meta.quiltmc.org/v3';
const String quiltMaven = 'https://maven.quiltmc.org/repository/release';
const String neoforgeMaven = 'https://maven.neoforged.net/releases';
const String forgeMaven = 'https://maven.minecraftforge.net';

/// Running a process (the installer): injected, a fake in tests.
abstract interface class ProcessRunner {
  /// Runs and returns the exit code; [onLine] receives stdout and stderr
  /// line by line.
  Future<int> run(
    String executable,
    List<String> args, {
    required String workingDirectory,
    void Function(String line)? onLine,
  });
}

/// [ProcessRunner] with dart:io.
final class IoProcessRunner implements ProcessRunner {
  const IoProcessRunner();

  @override
  Future<int> run(
    String executable,
    List<String> args, {
    required String workingDirectory,
    void Function(String line)? onLine,
  }) async {
    final proc = await Process.start(
      executable,
      args,
      workingDirectory: workingDirectory,
      runInShell: false,
    );
    unawaited(proc.stdin.close().catchError((Object _) {}));
    final lines = [
      proc.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter()),
      proc.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter()),
    ];
    await Future.wait([for (final s in lines) s.forEach((l) => onLine?.call(l))]);
    return proc.exitCode;
  }
}

/// A Minecraft version in the Mojang manifest.
final class MojangVersion {
  const MojangVersion({
    required this.id,
    required this.type,
    required this.url,
    this.sha1,
    this.releaseTime = 0,
  });

  final String id;

  /// `release`, `snapshot`, `old_beta`, `old_alpha`.
  final String type;
  final String url;
  final String? sha1;
  final int releaseTime;
}

/// The installer failed.
final class InstallFailed implements Exception {
  const InstallFailed(this.step, this.message);

  /// `version`, `download`, `installer`, `java`.
  final String step;
  final String message;
  @override
  String toString() => 'InstallFailed($step): $message';
}

/// What to install.
final class ServerInstallRequest {
  const ServerInstallRequest({
    required this.dir,
    required this.mcVersion,
    required this.loader,
    this.loaderVersion,
    this.javaPath,
    this.acceptEula = false,
  });

  /// Server folder (created if missing).
  final String dir;
  final String mcVersion;
  final Loader loader;

  /// Null: the latest stable for [mcVersion].
  final String? loaderVersion;

  /// Java for the installers (Quilt, NeoForge, Forge): the one chosen with
  /// ms_minecraft. If missing for these loaders → [InstallFailed] `java`
  /// (the UI shows the Temurin link, never an automatic download).
  final String? javaPath;

  /// The user pressed «Accept and create the server»: only then is eula.txt written.
  final bool acceptEula;
}

/// Outcome.
final class ServerInstallResult {
  const ServerInstallResult({
    required this.loader,
    required this.mcVersion,
    this.loaderVersion,
    required this.launchJar,
    this.javaMajor,
    this.eulaWritten = false,
  });

  final Loader loader;
  final String mcVersion;
  final String? loaderVersion;

  /// File to launch relative to the folder (jar or, for recent NeoForge/Forge,
  /// the `run.sh`/`run.bat` script created by the installer).
  final String launchJar;

  /// Java required by Mojang for this version, if known.
  final int? javaMajor;
  final bool eulaWritten;
}

/// The server installers.
final class ServerInstaller {
  ServerInstaller(this.dl, {ProcessRunner? runner}) : _run = runner ?? const IoProcessRunner();

  final Downloader dl;
  final ProcessRunner _run;

  // ---------------------------------------------------------------- versions

  /// Versions of the Mojang manifest, most recent first.
  Future<List<MojangVersion>> mojangVersions() async {
    final j = _o(await dl.fetchJson(mojangManifestUrl), 'manifest');
    final vs = j['versions'];
    if (vs is! List<Object?>) throw const InstallFailed('version', 'manifest without versions');
    return [
      for (final v in vs)
        if (v is Map<String, Object?> && v['id'] is String && v['url'] is String)
          MojangVersion(
            id: v['id']! as String,
            type: v['type'] as String? ?? 'release',
            url: v['url']! as String,
            sha1: v['sha1'] as String?,
            releaseTime:
                DateTime.tryParse(v['releaseTime'] as String? ?? '')?.millisecondsSinceEpoch ?? 0,
          ),
    ];
  }

  /// Latest Minecraft release.
  Future<String> latestRelease() async {
    final j = _o(await dl.fetchJson(mojangManifestUrl), 'manifest');
    final l = j['latest'];
    if (l is Map<String, Object?> && l['release'] is String) return l['release']! as String;
    throw const InstallFailed('version', 'manifest without latest.release');
  }

  /// Loader versions for [mcVersion], most recent first; `stable` if the
  /// source says so.
  Future<List<(String, bool)>> loaderVersions(Loader loader, String mcVersion) async {
    switch (loader) {
      case Loader.fabric || Loader.quilt:
        final base = loader == Loader.fabric ? fabricMeta : quiltMeta;
        final j = await dl.fetchJson('$base/versions/loader/${Uri.encodeComponent(mcVersion)}');
        if (j is! List<Object?>) return const [];
        return [
          for (final e in j)
            if (e is Map<String, Object?> && e['loader'] is Map<String, Object?>)
              if ((e['loader']! as Map<String, Object?>)['version'] case final String v)
                (
                  v,
                  (e['loader']! as Map<String, Object?>)['stable'] != false && !v.contains('beta'),
                ),
        ];
      case Loader.neoforge:
        final j = _o(
          await dl.fetchJson(
            'https://maven.neoforged.net/api/maven/versions/releases/net/neoforged/neoforge',
          ),
          'neoforge',
        );
        final all = (j['versions'] as List<Object?>? ?? const []).whereType<String>();
        final prefix = neoforgePrefix(mcVersion);
        if (prefix == null) return const [];
        return [
          for (final v in all.toList().reversed)
            if (v.startsWith(prefix)) (v, !v.contains('beta')),
        ];
      case Loader.forge:
        final j = _o(
          await dl.fetchJson(
            'https://files.minecraftforge.net/net/minecraftforge/forge/promotions_slim.json',
          ),
          'forge',
        );
        final promos = j['promos'];
        if (promos is! Map<String, Object?>) return const [];
        return [
          if (promos['$mcVersion-recommended'] case final String v) (v, true),
          if (promos['$mcVersion-latest'] case final String v)
            if (v != promos['$mcVersion-recommended']) (v, false),
        ];
      case Loader.vanilla || Loader.paper:
        return const [];
    }
  }

  // ---------------------------------------------------------------- install

  /// Installs the requested server. The vanilla server (`server.jar`,
  /// verified with Mojang's SHA-1) is always there: Fabric uses it next to
  /// its launcher, the Quilt/Forge/NeoForge installers find it already there.
  Future<ServerInstallResult> install(
    ServerInstallRequest r, {
    void Function(String line)? onLine,
  }) async {
    if (r.loader == Loader.paper) throw const InstallFailed('version', 'paper not supported');
    await Directory(r.dir).create(recursive: true);
    final javaMajor = await _vanilla(r.dir, r.mcVersion);
    String? lv = r.loaderVersion;
    if (r.loader != Loader.vanilla && lv == null) {
      final vs = await loaderVersions(r.loader, r.mcVersion);
      lv = (vs.where((v) => v.$2).firstOrNull ?? vs.firstOrNull)?.$1;
      if (lv == null) {
        throw InstallFailed('version', '${r.loader.name}: nessuna versione per ${r.mcVersion}');
      }
    }
    final launch = switch (r.loader) {
      Loader.vanilla || Loader.paper => 'server.jar',
      Loader.fabric => await _fabric(r.dir, r.mcVersion, lv!),
      Loader.quilt => await _quilt(r, lv!, onLine),
      Loader.neoforge => await _neoforge(r, lv!, onLine),
      Loader.forge => await _forge(r, lv!, onLine),
    };
    if (r.acceptEula) await acceptEula(r.dir);
    return ServerInstallResult(
      loader: r.loader,
      mcVersion: r.mcVersion,
      loaderVersion: r.loader == Loader.vanilla ? null : lv,
      launchJar: launch,
      javaMajor: javaMajor,
      eulaWritten: r.acceptEula,
    );
  }

  /// Mojang's `server.jar`; returns the required Java.
  Future<int?> _vanilla(String dir, String mc) async {
    final v = (await mojangVersions()).where((v) => v.id == mc).firstOrNull;
    if (v == null) throw InstallFailed('version', 'Minecraft $mc does not exist');
    final j = _o(await dl.fetchJson(v.url, sha1: v.sha1), 'version');
    final downloads = j['downloads'];
    final server = downloads is Map<String, Object?> ? downloads['server'] : null;
    if (server is! Map<String, Object?> || server['url'] is! String) {
      throw InstallFailed('version', 'Minecraft $mc has no server');
    }
    await dl.download(
      [server['url']! as String],
      p.join(dir, 'server.jar'),
      sha1: server['sha1'] as String?,
      size: server['size'] as int?,
    );
    final jv = j['javaVersion'];
    return jv is Map<String, Object?> && jv['majorVersion'] is int
        ? jv['majorVersion']! as int
        : null;
  }

  /// Fabric server launcher: `fabric-server-launch.jar` (the name
  /// ms_minecraft recognizes). The meta API gives no hash: the obtained one
  /// is recorded.
  Future<String> _fabric(String dir, String mc, String loader) async {
    final inst = await dl.fetchJson('$fabricMeta/versions/installer');
    final installer = inst is List<Object?>
        ? inst
              .whereType<Map<String, Object?>>()
              .where((e) => e['stable'] == true && e['version'] is String)
              .map((e) => e['version']! as String)
              .firstOrNull
        : null;
    if (installer == null) throw const InstallFailed('version', 'nessun installer Fabric');
    final url =
        '$fabricMeta/versions/loader/${Uri.encodeComponent(mc)}/'
        '${Uri.encodeComponent(loader)}/${Uri.encodeComponent(installer)}/server/jar';
    await dl.download([url], p.join(dir, 'fabric-server-launch.jar'));
    return 'fabric-server-launch.jar';
  }

  Future<String> _quilt(
    ServerInstallRequest r,
    String loader,
    void Function(String)? onLine,
  ) async {
    final java = _java(r);
    final inst = await dl.fetchJson('$quiltMeta/versions/installer');
    final v = inst is List<Object?>
        ? inst
              .whereType<Map<String, Object?>>()
              .map((e) => e['version'])
              .whereType<String>()
              .firstOrNull
        : null;
    if (v == null) throw const InstallFailed('version', 'nessun installer Quilt');
    final base = '$quiltMaven/org/quiltmc/quilt-installer/$v/quilt-installer-$v.jar';
    final jar = await _installerJar(r.dir, base, 'quilt-installer.jar');
    try {
      await _exec(
        java,
        ['-jar', jar, 'install', 'server', r.mcVersion, loader, '--install-dir=${r.dir}'],
        r.dir,
        onLine,
      );
    } finally {
      await File(jar).delete().catchError((Object _) => File(jar));
    }
    return 'quilt-server-launch.jar';
  }

  Future<String> _neoforge(
    ServerInstallRequest r,
    String version,
    void Function(String)? onLine,
  ) async {
    final java = _java(r);
    final url = '$neoforgeMaven/net/neoforged/neoforge/$version/neoforge-$version-installer.jar';
    final jar = await _installerJar(r.dir, url, 'neoforge-installer.jar');
    try {
      await _exec(java, ['-jar', jar, '--installServer', r.dir], r.dir, onLine);
    } finally {
      await File(jar).delete().catchError((Object _) => File(jar));
      await File('$jar.log').delete().catchError((Object _) => File(jar));
    }
    return Platform.isWindows ? 'run.bat' : 'run.sh';
  }

  Future<String> _forge(
    ServerInstallRequest r,
    String version,
    void Function(String)? onLine,
  ) async {
    final java = _java(r);
    final full = '${r.mcVersion}-$version';
    final url = '$forgeMaven/net/minecraftforge/forge/$full/forge-$full-installer.jar';
    final jar = await _installerJar(r.dir, url, 'forge-installer.jar');
    try {
      await _exec(java, ['-jar', jar, '--installServer', r.dir], r.dir, onLine);
    } finally {
      await File(jar).delete().catchError((Object _) => File(jar));
      await File('$jar.log').delete().catchError((Object _) => File(jar));
    }
    return Platform.isWindows ? 'run.bat' : 'run.sh';
  }

  String _java(ServerInstallRequest r) {
    final j = r.javaPath;
    if (j == null || j.isEmpty) throw const InstallFailed('java', 'Java required');
    return j;
  }

  /// Downloads an installer from the maven, verified with the `.sha1` next
  /// to it if the maven publishes it.
  Future<String> _installerJar(String dir, String url, String name) async {
    String? sha1;
    try {
      final b = await dl.fetch('$url.sha1', max: 256);
      final s = utf8.decode(b, allowMalformed: true).trim().split(RegExp(r'\s+')).first;
      if (RegExp(r'^[0-9a-fA-F]{40}$').hasMatch(s)) sha1 = s.toLowerCase();
    } on DownloadFailed {
      sha1 = null; // not published by the maven: download unverified
    }
    final dest = p.join(dir, '$modpackTmpDir-$name');
    await dl.download([url], dest, sha1: sha1);
    return dest;
  }

  Future<void> _exec(
    String java,
    List<String> args,
    String dir,
    void Function(String)? onLine,
  ) async {
    final code = await _run.run(java, args, workingDirectory: dir, onLine: onLine);
    if (code != 0) throw InstallFailed('installer', 'exited with code $code');
  }

  static Map<String, Object?> _o(Object? j, String what) =>
      j is Map<String, Object?> ? j : throw InstallFailed('version', '$what: invalid response');
}

/// Prefix of NeoForge versions for a Minecraft version:
/// `1.21.1` → `21.1.`, `1.20.4` → `20.4.`, `1.21` → `21.0.`; year-based
/// numbering `26.1` → `26.1.0.`, `26.1.2` → `26.1.2.`. Null if not
/// recognizable (NeoForge exists since 1.20.2).
String? neoforgePrefix(String mc) {
  final f = mc.split('.');
  if (f.any((s) => int.tryParse(s) == null)) return null;
  final n = f.map(int.parse).toList();
  if (n[0] == 1 && n.length >= 2) {
    if (n[1] < 20) return null;
    return '${n[1]}.${n.length >= 3 ? n[2] : 0}.';
  }
  if (n[0] >= 26 && n.length >= 2) return '${n[0]}.${n[1]}.${n.length >= 3 ? n[2] : 0}.';
  return null;
}
