// Modpack services that tests can replace: HTTP transport to Modrinth and
// the loader sites, response cache, installer execution, and the PC tools
// for the players' pack (Prism Launcher, official launcher, Downloads
// folder, opening links). In tests everything is fake: never the real
// network, never real processes.
import 'dart:io';

import 'package:ms_modpack/io.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:path/path.dart' as p;

import 'pack_browser.dart';

/// App version in the Modrinth User-Agent.
const modpackAppVersion = '0.1.0';

/// PC tools for the players' pack.
abstract interface class ClientTools {
  /// Prism Launcher executable, or null if there is none.
  Future<String?> prism();

  /// Opens [mrpack] in Prism's import window.
  Future<void> openInPrism(String exe, String mrpack);

  /// Official launcher folder (`.minecraft`) if it exists, or null.
  String? officialLauncher();

  /// Folder where exported files end up (the user's Downloads).
  String downloads();

  /// Opens [url] in the system browser.
  Future<void> openUrl(String url);
}

/// Real tools: they look in the usual paths of each system.
final class IoClientTools implements ClientTools {
  const IoClientTools({this.env = const {}});

  /// Environment variables (the process's own if empty).
  final Map<String, String> env;

  Map<String, String> get _env => env.isEmpty ? Platform.environment : env;

  String get _home => _env['HOME'] ?? _env['USERPROFILE'] ?? Directory.current.path;

  @override
  Future<String?> prism() async {
    final candidates = <String>[
      if (Platform.isWindows) ...[
        p.join(_env['LOCALAPPDATA'] ?? '', 'Programs', 'PrismLauncher', 'prismlauncher.exe'),
        p.join(_env['ProgramFiles'] ?? r'C:\Program Files', 'PrismLauncher', 'prismlauncher.exe'),
      ] else if (Platform.isMacOS) ...[
        '/Applications/Prism Launcher.app/Contents/MacOS/prismlauncher',
        p.join(_home, 'Applications', 'Prism Launcher.app', 'Contents', 'MacOS', 'prismlauncher'),
      ] else ...[
        for (final d in (_env['PATH'] ?? '/usr/bin:/usr/local/bin').split(':'))
          if (d.isNotEmpty) p.join(d, 'prismlauncher'),
        '/var/lib/flatpak/exports/bin/org.prismlauncher.PrismLauncher',
        p.join(_home, '.local/share/flatpak/exports/bin/org.prismlauncher.PrismLauncher'),
      ],
    ];
    for (final c in candidates) {
      if (c.isNotEmpty && File(c).existsSync()) return c;
    }
    return null;
  }

  @override
  Future<void> openInPrism(String exe, String mrpack) async {
    // `--import` opens Prism's import dialog with the file
    await Process.start(exe, ['--import', mrpack], mode: ProcessStartMode.detached);
  }

  @override
  String? officialLauncher() {
    final dir = Platform.isWindows
        ? p.join(_env['APPDATA'] ?? '', '.minecraft')
        : Platform.isMacOS
        ? p.join(_home, 'Library', 'Application Support', 'minecraft')
        : p.join(_home, '.minecraft');
    return Directory(dir).existsSync() ? dir : null;
  }

  @override
  String downloads() {
    final d = p.join(_home, 'Downloads');
    return Directory(d).existsSync() ? d : _home;
  }

  @override
  Future<void> openUrl(String url) async {
    final u = Uri.tryParse(url);
    if (u == null || (u.scheme != 'https' && u.scheme != 'http')) return;
    final (cmd, args) = Platform.isWindows
        ? ('rundll32', ['url.dll,FileProtocolHandler', url])
        : Platform.isMacOS
        ? ('open', [url])
        : ('xdg-open', [url]);
    await Process.start(cmd, args, mode: ProcessStartMode.detached);
  }
}

/// The modpack dependencies.
final class ModpackEnv {
  ModpackEnv({
    required this.transport,
    ResponseCache? cache,
    this.tools = const IoClientTools(),
    this.runner,
    this.retryEvery = const Duration(seconds: 30),
    Future<void> Function(Duration)? sleep,
    String? iconDir,
    Downloader? downloader,
    this.scanMods = scanModFiles,
  }) : icons = IconCache(transport, userAgent: modrinthUserAgent(modpackAppVersion), dir: iconDir),
       modrinth = ModrinthClient(
         transport: transport,
         userAgent: modrinthUserAgent(modpackAppVersion),
         cache: cache,
         sleep: sleep,
       ),
       downloader =
           downloader ?? Downloader(transport, userAgent: modrinthUserAgent(modpackAppVersion));

  /// The real services: dart:io HTTP and a disk cache in [configDir].
  factory ModpackEnv.io(String configDir, {Map<String, String> env = const {}}) => ModpackEnv(
    transport: IoHttpTransport(),
    cache: FileResponseCache(p.join(configDir, 'cache', 'modrinth')),
    tools: IoClientTools(env: env),
    iconDir: p.join(configDir, 'cache', 'icons'),
    // large files (modpack, mods, server) download off the UI thread
    downloader: Downloader.isolated(userAgent: modrinthUserAgent(modpackAppVersion)),
    scanMods: scanModFilesIsolated,
  );

  final HttpTransport transport;
  final ModrinthClient modrinth;
  final Downloader downloader;

  /// The mod jars of a folder, with their hashes ([scanModFiles]).
  final Future<List<LocalFile>> Function(String root) scanMods;
  final ClientTools tools;

  /// Modrinth project icons (memory and disk).
  final IconCache icons;

  /// Runner for the loader installers (null = real processes).
  final ProcessRunner? runner;

  /// How often Modrinth is retried when it does not respond.
  final Duration retryEvery;

  ServerInstaller installer() => ServerInstaller(downloader, runner: runner);
}
