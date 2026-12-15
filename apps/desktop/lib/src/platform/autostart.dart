// Start with the system (opt-in), without plugins:
//   Linux:   ~/.config/autostart/minesync.desktop (XDG Autostart)
//   macOS:   ~/Library/LaunchAgents/<id>.plist with RunAtLoad
//   Windows: "MineSync" value in HKCU\Software\Microsoft\Windows\CurrentVersion\Run
// The command is the launcher (MINESYNC_LAUNCHER, passed by the launcher
// itself), not the version folder, which changes on every update. An app
// started this way gets --autostart and stays in the system tray.
import 'dart:io';

import 'platform.dart';

/// Argument the system uses to start the app at login.
const autostartArg = '--autostart';

/// Runs a command (replaceable in tests).
typedef CommandRunner = Future<ProcessResult> Function(String exe, List<String> args);

Future<ProcessResult> _run(String exe, List<String> args) => Process.run(exe, args);

enum HostOs { linux, macos, windows }

HostOs get hostOs => Platform.isWindows
    ? HostOs.windows
    : Platform.isMacOS
    ? HostOs.macos
    : HostOs.linux;

/// Command to register: the launcher if there is one (the AppImage itself
/// when running from it), otherwise the running executable.
///
/// macOS: MineSync.app opened where it was downloaded is run by Gatekeeper
/// from a random read-only copy (App Translocation, a new path on every
/// start), or straight from the dmg under /Volumes. Neither path survives:
/// the copy in Applications is used if there is one.
String launchCommand(
  Map<String, String> env, {
  HostOs? os,
  bool Function(String path) exists = _exists,
}) {
  final cmd = env['MINESYNC_LAUNCHER'] ?? env['APPIMAGE'] ?? Platform.resolvedExecutable;
  if ((os ?? hostOs) != HostOs.macos || !isTransientMacPath(cmd)) return cmd;
  const inBundle = 'MineSync.app/Contents/MacOS/MineSync';
  final home = env['HOME'];
  for (final c in ['/Applications/$inBundle', if (home != null) '$home/Applications/$inBundle']) {
    if (exists(c)) return c;
  }
  return cmd;
}

/// A path Gatekeeper or the dmg made up, gone after this run.
bool isTransientMacPath(String path) =>
    path.contains('/AppTranslocation/') || path.startsWith('/Volumes/');

bool _exists(String path) => File(path).existsSync();

final class SystemAutostart implements AutostartService {
  SystemAutostart({
    required this.command,
    required this.env,
    HostOs? os,
    this.run = _run,
    this.label = 'io.github.alesdrnz.minesync',
  }) : os = os ?? hostOs;

  final String command;
  final Map<String, String> env;
  final HostOs os;
  final CommandRunner run;

  /// Label of the LaunchAgent on macOS.
  final String label;

  static const _runKey = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
  static const _valueName = 'MineSync';

  String get _home => env['HOME'] ?? env['USERPROFILE'] ?? '.';

  /// File that registers the start (Linux and macOS).
  String get entryPath => switch (os) {
    HostOs.linux => () {
      final xdg = env['XDG_CONFIG_HOME'];
      final base = xdg != null && xdg.isNotEmpty ? xdg : '$_home/.config';
      return '$base/autostart/minesync.desktop';
    }(),
    HostOs.macos => '$_home/Library/LaunchAgents/$label.plist',
    HostOs.windows => '',
  };

  String get _windowsValue => '"$command" $autostartArg';

  @override
  Future<bool> get enabled async {
    if (os == HostOs.windows) {
      final r = await run('reg', ['query', _runKey, '/v', _valueName]);
      return r.exitCode == 0 && '${r.stdout}'.contains(command);
    }
    final f = File(entryPath);
    return f.existsSync() && f.readAsStringSync().contains(_escape(command));
  }

  @override
  Future<void> setEnabled(bool on) async {
    if (os == HostOs.windows) {
      final args = on
          ? ['add', _runKey, '/v', _valueName, '/t', 'REG_SZ', '/d', _windowsValue, '/f']
          : ['delete', _runKey, '/v', _valueName, '/f'];
      final r = await run('reg', args);
      // "delete" of a value that does not exist exits with 1: that is fine
      if (r.exitCode != 0 && on) throw ProcessException('reg', args, '${r.stderr}', r.exitCode);
      return;
    }
    final f = File(entryPath);
    if (!on) {
      if (f.existsSync()) f.deleteSync();
      return;
    }
    f.parent.createSync(recursive: true);
    final tmp = File('${f.path}.tmp');
    tmp.writeAsStringSync(os == HostOs.linux ? _desktopEntry() : _launchAgent(), flush: true);
    tmp.renameSync(f.path);
  }

  String _desktopEntry() =>
      '''
[Desktop Entry]
Type=Application
Name=MineSync
Exec="${_escape(command)}" $autostartArg
Icon=minesync
Terminal=false
X-GNOME-Autostart-enabled=true
''';

  String _launchAgent() =>
      '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$label</string>
  <key>ProgramArguments</key>
  <array>
    <string>${_xml(command)}</string>
    <string>$autostartArg</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
</dict>
</plist>
''';

  /// Exec of .desktop entries: inside the quotes, " ` $ \ must be escaped.
  String _escape(String s) =>
      os == HostOs.linux ? s.replaceAllMapped(RegExp(r'["`$\\]'), (m) => '\\${m[0]}') : _xml(s);

  static String _xml(String s) =>
      s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
}
