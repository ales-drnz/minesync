// Where things live, per operating system.
//
// Windows: per-user install in %LOCALAPPDATA%\MineSync (no admin):
//   MineSync.exe (launcher, which the Start menu shortcut points to) and
//   versions\<v>\ next to it. Root = launcher folder.
// Linux, portable folder: minesync-launcher + versions/<v>/ next to it.
//   Root = launcher folder.
// Linux, AppImage: the AppImage (read-only) contains the launcher and a
//   starting version in $APPDIR/bootstrap; downloaded versions go in
//   $XDG_DATA_HOME/MineSync (usually ~/.local/share/MineSync).
// macOS: MineSync.app holds the launcher (Contents/MacOS/minesync-launcher,
//   run by the native stub Contents/MacOS/MineSync) with the starting
//   version in Contents/Resources/bootstrap; versions go in
//   ~/Library/Application Support/MineSync/versions/<v>/MineSync.app.
//
// In the "read-only" cases (AppImage, .app) the launcher does not update
// itself: it changes only by installing a new package.
import 'dart:io';

import 'package:path/path.dart' as p;

/// Layout of the installation as seen by the launcher.
final class LauncherLayout {
  const LauncherLayout({
    required this.root,
    required this.selfPath,
    this.bootstrapDir,
    this.selfUpdate = true,
  });

  /// Computes the layout for the launcher at [selfPath]. Variables for
  /// tests: MINESYNC_ROOT_OVERRIDE, MINESYNC_BOOTSTRAP_OVERRIDE.
  factory LauncherLayout.detect(
    Map<String, String> env,
    String selfPath, {
    bool? macOS,
    bool? linux,
  }) {
    final l = _detect(env, selfPath, macOS ?? Platform.isMacOS, linux ?? Platform.isLinux);
    final boot = env['MINESYNC_BOOTSTRAP_OVERRIDE'];
    if (boot == null || boot.isEmpty) return l;
    return LauncherLayout(
      root: l.root,
      selfPath: selfPath,
      bootstrapDir: boot,
      selfUpdate: l.selfUpdate,
    );
  }

  static LauncherLayout _detect(
    Map<String, String> env,
    String selfPath,
    bool isMac,
    bool isLinux,
  ) {
    final override = env['MINESYNC_ROOT_OVERRIDE'];
    final dir = p.dirname(selfPath);
    if (override != null && override.isNotEmpty) {
      return LauncherLayout(root: override, selfPath: selfPath);
    }
    final home = env['HOME'] ?? '.';
    final appBundle = _macAppBundle(selfPath);
    if (isMac && appBundle != null) {
      return LauncherLayout(
        root: p.join(home, 'Library', 'Application Support', 'MineSync'),
        selfPath: selfPath,
        bootstrapDir: p.join(appBundle, 'Contents', 'Resources', 'bootstrap'),
        selfUpdate: false,
      );
    }
    final appDir = env['APPDIR'];
    if (isLinux && env['APPIMAGE'] != null && appDir != null) {
      final xdg = env['XDG_DATA_HOME'];
      final data = xdg != null && xdg.isNotEmpty ? xdg : p.join(home, '.local', 'share');
      return LauncherLayout(
        root: p.join(data, 'MineSync'),
        selfPath: selfPath,
        bootstrapDir: p.join(appDir, 'bootstrap'),
        selfUpdate: false,
      );
    }
    return LauncherLayout(root: dir, selfPath: selfPath, bootstrapDir: p.join(dir, 'bootstrap'));
  }

  /// Root of the installation (state.json, versions/, run/).
  final String root;

  /// The running launcher.
  final String selfPath;

  /// Starting version included in the package (folder with .manifest.json),
  /// or null. If newer than the current one it is installed.
  final String? bootstrapDir;

  /// Whether the launcher can replace itself with that of a new version.
  final bool selfUpdate;

  static String? _macAppBundle(String self) {
    final macos = p.dirname(self);
    final contents = p.dirname(macos);
    final app = p.dirname(contents);
    if (p.basename(macos) == 'MacOS' &&
        p.basename(contents) == 'Contents' &&
        app.endsWith('.app')) {
      return app;
    }
    return null;
  }
}
