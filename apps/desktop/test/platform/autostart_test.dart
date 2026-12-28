// Start with the system: the right files and commands for each system,
// without touching the real one (temporary HOME, fake reg command).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/platform/autostart.dart';
import 'package:ms_minecraft/ms_minecraft.dart' show HostOs;

void main() {
  late Directory home;
  setUp(() => home = Directory.systemTemp.createTempSync('ms_autostart'));
  tearDown(() => home.deleteSync(recursive: true));

  test('Linux: XDG entry in ~/.config/autostart, with --autostart', () async {
    final a = SystemAutostart(
      command: '/opt/Mine Sync/minesync-launcher',
      env: {'HOME': home.path},
      os: HostOs.linux,
    );
    expect(await a.enabled, isFalse);
    await a.setEnabled(true);
    final f = File('${home.path}/.config/autostart/minesync.desktop');
    expect(f.readAsStringSync(), contains('Exec="/opt/Mine Sync/minesync-launcher" --autostart'));
    expect(await a.enabled, isTrue);
    await a.setEnabled(false);
    expect(f.existsSync(), isFalse);
    expect(await a.enabled, isFalse);
  });

  test('Linux: XDG_CONFIG_HOME and special characters in the path', () async {
    final a = SystemAutostart(
      command: r'/x/$a"b',
      env: {'HOME': home.path, 'XDG_CONFIG_HOME': '${home.path}/cfg'},
      os: HostOs.linux,
    );
    await a.setEnabled(true);
    final text = File('${home.path}/cfg/autostart/minesync.desktop').readAsStringSync();
    expect(text, contains(r'Exec="/x/\$a\"b" --autostart'));
    expect(await a.enabled, isTrue);
  });

  test('macOS: LaunchAgent with RunAtLoad', () async {
    final a = SystemAutostart(
      command: '/Applications/MineSync.app/Contents/MacOS/MineSync',
      env: {'HOME': home.path},
      os: HostOs.macos,
      label: 'test.minesync',
    );
    await a.setEnabled(true);
    final f = File('${home.path}/Library/LaunchAgents/test.minesync.plist');
    final text = f.readAsStringSync();
    expect(text, contains('<string>/Applications/MineSync.app/Contents/MacOS/MineSync</string>'));
    expect(text, contains('<key>RunAtLoad</key>'));
    expect(await a.enabled, isTrue);
    await a.setEnabled(false);
    expect(f.existsSync(), isFalse);
  });

  test('Windows: value in the HKCU Run key', () async {
    final calls = <List<String>>[];
    var stored = '';
    Future<ProcessResult> reg(String exe, List<String> args) async {
      calls.add([exe, ...args]);
      if (args.first == 'add') stored = args[args.indexOf('/d') + 1];
      if (args.first == 'delete') stored = '';
      final found = args.first == 'query' && stored.isNotEmpty;
      return ProcessResult(0, args.first == 'query' && !found ? 1 : 0, found ? stored : '', '');
    }

    final a = SystemAutostart(
      command: r'C:\Users\u\AppData\Local\MineSync\MineSync.exe',
      env: const {},
      os: HostOs.windows,
      run: reg,
    );
    expect(await a.enabled, isFalse);
    await a.setEnabled(true);
    expect(calls.last, contains(r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run'));
    expect(stored, r'"C:\Users\u\AppData\Local\MineSync\MineSync.exe" --autostart');
    expect(await a.enabled, isTrue);
    await a.setEnabled(false);
    expect(calls.last.sublist(0, 2), ['reg', 'delete']);
    expect(await a.enabled, isFalse);
  });

  test('command: the launcher if present, then the AppImage, then the executable', () {
    expect(launchCommand({'MINESYNC_LAUNCHER': 'L', 'APPIMAGE': 'A'}), 'L');
    expect(launchCommand({'APPIMAGE': 'A'}), 'A');
    expect(launchCommand(const {}), Platform.resolvedExecutable);
  });

  group('macOS launch command', () {
    const translocated =
        '/private/var/folders/x/T/AppTranslocation/1A2B/d/MineSync.app/Contents/MacOS/MineSync';
    const installed = '/Applications/MineSync.app/Contents/MacOS/MineSync';

    test('translocated or on the dmg: the copy in Applications', () {
      for (final cmd in [translocated, '/Volumes/MineSync/MineSync.app/Contents/MacOS/MineSync']) {
        expect(
          launchCommand(
            {'MINESYNC_LAUNCHER': cmd},
            os: HostOs.macos,
            exists: (p) => p == installed,
          ),
          installed,
        );
      }
    });

    test('also in ~/Applications', () {
      const mine = '/Users/a/Applications/MineSync.app/Contents/MacOS/MineSync';
      expect(
        launchCommand(
          {'MINESYNC_LAUNCHER': translocated, 'HOME': '/Users/a'},
          os: HostOs.macos,
          exists: (p) => p == mine,
        ),
        mine,
      );
    });

    test('no copy in Applications, or already a stable path: unchanged', () {
      expect(
        launchCommand({'MINESYNC_LAUNCHER': translocated}, os: HostOs.macos, exists: (_) => false),
        translocated,
      );
      expect(
        launchCommand({'MINESYNC_LAUNCHER': installed}, os: HostOs.macos, exists: (_) => true),
        installed,
      );
      expect(
        launchCommand(
          {'MINESYNC_LAUNCHER': '/Volumes/x/MineSync'},
          os: HostOs.linux,
          exists: (_) => true,
        ),
        '/Volumes/x/MineSync',
      );
    });
  });
}
