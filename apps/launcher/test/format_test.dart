// Formats: semver, manifest signature, tar, installation state, per-system
// layout, PE header.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:minesync_launcher/minesync_launcher.dart';
import 'package:minesync_launcher/src/fsutil.dart' show isTransientWindowsError;
import 'package:minesync_launcher/src/tar.dart';
import 'package:minesync_launcher/update.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

Manifest _m(String v, {String platform = 'linux-x64'}) => Manifest(
  version: v,
  platform: platform,
  kind: PackageKind.archive,
  archiveName: 'a.tar.gz',
  archiveSize: 10,
  archiveSha256: '0' * 64,
  entrypoint: 'minesync_desktop',
);

void main() {
  describeExitTests();
  group('semver', () {
    test('only strictly newer versions', () {
      expect(isNewer('0.1.1', '0.1.0'), isTrue);
      expect(isNewer('0.2.0', '0.1.9'), isTrue);
      expect(isNewer('1.0.0', '1.0.0-rc.2'), isTrue);
      expect(isNewer('1.0.0-rc.10', '1.0.0-rc.2'), isTrue);
      expect(isNewer('0.1.0', '0.1.0'), isFalse);
      expect(isNewer('0.0.9', '0.1.0'), isFalse);
      expect(isNewer('1.0.0-rc.1', '1.0.0'), isFalse);
    });

    test('what is not semver never updates', () {
      expect(isNewer('0.2.0', 'dev'), isFalse);
      expect(isNewer('latest', '0.1.0'), isFalse);
      expect(isNewer('01.0.0', '0.1.0'), isFalse);
      expect(isNewer('1.0.0+build', '0.1.0'), isFalse);
    });
  });

  group('manifest signature', () {
    late String seed, pub;
    setUpAll(() async => (seed, pub) = await generateKeyPair());

    test('valid signature: manifest read', () async {
      final b = _m('0.1.1').encode();
      final m = await verifyManifest(b, await signBytes(b, seed), pub);
      expect(m.version, '0.1.1');
    });

    test('bytes modified after signing: rejected', () async {
      final b = _m('0.1.1').encode();
      final sig = await signBytes(b, seed);
      final t = Uint8List.fromList(utf8.encode(utf8.decode(b).replaceFirst('0.1.1', '0.1.2')));
      expect(() => verifyManifest(t, sig, pub), throwsA(isA<SignatureException>()));
    });

    test('other key, non-base64 signature or wrong length: rejected', () async {
      final b = _m('0.1.1').encode();
      final (other, _) = await generateKeyPair();
      expect(
        () async => verifyManifest(b, await signBytes(b, other), pub),
        throwsA(isA<SignatureException>()),
      );
      expect(() => verifyManifest(b, 'no!!', pub), throwsA(isA<SignatureException>()));
      expect(
        () => verifyManifest(b, base64.encode([1, 2]), pub),
        throwsA(isA<SignatureException>()),
      );
      expect(
        () async => verifyManifest(b, await signBytes(b, seed), ''),
        throwsA(isA<SignatureException>()),
      );
    });

    test('signed but for another app: rejected', () async {
      final j = _m('0.1.1').toJson()..['app'] = 'altro';
      final b = Uint8List.fromList(utf8.encode(jsonEncode(j)));
      expect(
        () async => verifyManifest(b, await signBytes(b, seed), pub),
        throwsA(isA<SignatureException>()),
      );
    });
  });

  group('tar', () {
    test('round trip with long names (PAX) and symlinks', () async {
      final long = '${'d' * 80}/${'f' * 60}.txt';
      final tar = buildTar([
        TarEntryIn.file('a.txt', Uint8List.fromList([1, 2, 3]), mode: 493),
        TarEntryIn.file(long, Uint8List.fromList(List.filled(1000, 7))),
        TarEntryIn.link('lib/x.so.1', 'x.so'),
      ]);
      final r = TarReader(Stream.value(tar));
      final got = <String, (TarType, int, String?)>{};
      while (true) {
        final h = await r.next();
        if (h == null) break;
        var n = 0;
        if (h.type == TarType.file) await r.readData(h, (c) => n += c.length);
        got[h.path] = (h.type, n, h.linkTarget);
      }
      expect(got['a.txt'], (TarType.file, 3, null));
      expect(got[long], (TarType.file, 1000, null));
      expect(got['lib/x.so.1'], (TarType.symlink, 0, 'x.so'));
    });

    Uint8List withType(int type) {
      final b = buildTar([TarEntryIn.file('a', Uint8List(1))])..[156] = type;
      var sum = 0;
      for (var i = 0; i < 512; i++) {
        sum += (i >= 148 && i < 156) ? 0x20 : b[i];
      }
      b.setRange(148, 156, ascii.encode('${sum.toRadixString(8).padLeft(6, '0')}\x00 '));
      return b;
    }

    test('hardlinks, devices and fifos rejected', () async {
      expect(await TarReader(Stream.value(withType(0x30))).next(), isNotNull);
      for (final t in ['1', '3', '4', '6']) {
        expect(
          () => TarReader(Stream.value(withType(t.codeUnitAt(0)))).next(),
          throwsA(isA<TarFormatException>()),
          reason: 'type $t',
        );
      }
    });

    test('header checksum is checked', () async {
      final b = buildTar([TarEntryIn.file('a', Uint8List(1))])..[0] = 0x62;
      expect(() => TarReader(Stream.value(b)).next(), throwsA(isA<TarFormatException>()));
    });
  });

  group('installation', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('ms_inst'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('unreadable state.json counts as empty state', () async {
      final inst = Install(tmp.path);
      await File(inst.statePath).writeAsString('{rotto');
      expect((await inst.readState()).current, isNull);
      await File(inst.statePath).writeAsString('{"current": 3}');
      expect((await inst.readState()).current, isNull);
    });

    test('installed versions: only complete folders, newest first', () async {
      final inst = Install(tmp.path);
      for (final v in ['0.1.0', '0.10.0', '0.2.0', '0.3.0.partial', '0.4.0']) {
        final d = Directory(inst.versionDir(v))..createSync(recursive: true);
        if (v != '0.4.0') {
          File(p.join(d.path, versionManifestName)).writeAsStringSync(jsonEncode({'version': v}));
        }
      }
      expect(await inst.installedVersions(), ['0.10.0', '0.2.0', '0.1.0']);
    });

    test('cleanup: keeps current, previous and pending', () async {
      final inst = Install(tmp.path);
      for (final v in ['0.1.0', '0.2.0', '0.3.0', '0.4.0', '0.5.0.partial']) {
        Directory(inst.versionDir(v)).createSync(recursive: true);
      }
      Directory(inst.runDir).createSync();
      File(inst.healthFile('0.1.0')).writeAsStringSync('0.1.0');
      File(inst.healthFile('0.3.0')).writeAsStringSync('0.3.0');
      final removed = await inst.cleanup(
        InstallState(current: '0.3.0', previous: '0.2.0', pending: '0.4.0'),
      );
      expect(removed.toSet(), {'0.1.0', '0.5.0.partial'});
      expect(File(inst.healthFile('0.1.0')).existsSync(), isFalse);
      expect(File(inst.healthFile('0.3.0')).existsSync(), isTrue);
    });
  });

  group('layout', () {
    test('Windows and portable Linux: root = launcher folder', () {
      final self = p.join('opt', 'MineSync', 'minesync-launcher');
      final l = LauncherLayout.detect(const {}, self, macOS: false, linux: true);
      expect(l.root, p.join('opt', 'MineSync'));
      expect(l.selfUpdate, isTrue);
    });

    test('macOS: MineSync.app is the launcher, versions in Application Support', () {
      final self = p.join('Applications', 'MineSync.app', 'Contents', 'MacOS', 'MineSync');
      final l = LauncherLayout.detect(const {'HOME': 'h'}, self, macOS: true, linux: false);
      expect(l.root, p.join('h', 'Library', 'Application Support', 'MineSync'));
      expect(
        l.bootstrapDir,
        p.join('Applications', 'MineSync.app', 'Contents', 'Resources', 'bootstrap'),
      );
      expect(l.selfUpdate, isFalse);
    });

    test('AppImage: versions in XDG_DATA_HOME, starting version inside the image', () {
      final env = {'HOME': 'h', 'APPIMAGE': 'x.AppImage', 'APPDIR': 'mnt'};
      final l = LauncherLayout.detect(env, p.join('mnt', 'launcher'), macOS: false, linux: true);
      expect(l.root, p.join('h', '.local', 'share', 'MineSync'));
      expect(l.bootstrapDir, p.join('mnt', 'bootstrap'));
      expect(l.selfUpdate, isFalse);
    });
  });

  group('PE', () {
    Uint8List fakePe({int magic = 0x20b}) {
      final b = Uint8List(512);
      b[0] = 0x4d;
      b[1] = 0x5a;
      final d = ByteData.sublistView(b)..setUint32(0x3c, 0x80, Endian.little);
      b.setRange(0x80, 0x84, [0x50, 0x45, 0, 0]);
      d
        ..setUint16(0x80 + 24, magic, Endian.little)
        ..setUint16(0x80 + 24 + 68, peSubsystemConsole, Endian.little);
      return b;
    }

    test('from console to GUI', () {
      for (final magic in [0x10b, 0x20b]) {
        final b = fakePe(magic: magic);
        expect(peSubsystem(b), peSubsystemConsole);
        setPeSubsystem(b, peSubsystemGui);
        expect(peSubsystem(b), peSubsystemGui);
      }
    });

    test('files that are not PE rejected', () {
      expect(() => peSubsystem(Uint8List(512)), throwsFormatException);
      expect(() => peSubsystem(fakePe(magic: 0x1234)), throwsFormatException);
    });
  });
}

// app exit codes in launcher.log: native crashes and signals made readable
void describeExitTests() {
  test('describeExit: native Windows crashes, signals, app codes', () {
    expect(describeExit(-1073741819), contains('access violation'));
    expect(describeExit(0xC0000409), contains('stack buffer overrun'));
    expect(describeExit(-9), '-9 (signal 9)');
    expect(describeExit(exitRestart), contains('update'));
    expect(describeExit(exitSecondary), contains('already running'));
    expect(describeExit(42), '42');
  });

  group('launcher files', () {
    test('only transient Windows errors are retried', () {
      expect([5, 32, 33, null].every(isTransientWindowsError), isTrue);
      // missing, path missing, exists, already exists, disk full, other drive
      expect([2, 3, 80, 183, 112, 17].any(isTransientWindowsError), isFalse);
    });

    test('a failed swap puts the old launcher back', () async {
      final d = await Directory.systemTemp.createTemp('swap');
      addTearDown(() => d.delete(recursive: true));
      final self = p.join(d.path, 'MineSync.exe');
      final fresh = '$self.new';
      final old = '$self.old';
      await File(self).writeAsString('old launcher');
      await File(fresh).writeAsString('new launcher');
      var calls = 0;
      Future<void> rename(String from, String to) async {
        if (++calls == 2) throw FileSystemException('denied', from);
        await File(from).rename(to);
      }

      await expectLater(
        swapExecutable(self, fresh, old, rename: rename),
        throwsA(isA<FileSystemException>()),
      );
      expect(await File(self).readAsString(), 'old launcher');
      expect(await File(old).exists(), isFalse);
      expect(await File(fresh).exists(), isFalse);

      await File(fresh).writeAsString('new launcher');
      await swapExecutable(self, fresh, old);
      expect(await File(self).readAsString(), 'new launcher');
      expect(await File(old).readAsString(), 'old launcher');
    });
  });

  group('macOS', () {
    test('detaches only when started by LaunchServices, once', () {
      var asked = 0;
      bool d(bool mac, StdoutReader out, [Map<String, String> env = const {}]) =>
          shouldDetach(macOS: mac, env: env, stdout: () => (asked++, out).$2);
      expect(d(true, StdoutReader.nobody), isTrue); // Finder, Dock, launchd
      expect(d(true, StdoutReader.terminal), isFalse);
      expect(d(true, StdoutReader.pipe), isFalse); // tests, CI
      expect(d(true, StdoutReader.nobody, {'MINESYNC_DETACHED': '1'}), isFalse);
      asked = 0;
      // elsewhere stdout is not even looked at (Windows may have no handle)
      expect(d(false, StdoutReader.nobody), isFalse);
      expect(asked, 0);
    });

    test('/dev/null is nobody, a pipe is a pipe', () async {
      // Dart's stdioType calls /dev/null a terminal: a launch from Finder
      // would look like one from a shell and the launcher would not detach
      final dir = await Directory.systemTemp.createTemp('reader');
      addTearDown(() => dir.delete(recursive: true));
      Future<String> reader(String redirect) async {
        final out = p.join(dir.path, 'out');
        final r = await Process.run('sh', [
          '-c',
          '"${Platform.resolvedExecutable}" run test/support/stdout_reader.dart "$out" $redirect',
        ]);
        expect(r.exitCode, 0, reason: '${r.stderr}');
        return File(out).readAsString();
      }

      expect(await reader('> /dev/null'), 'nobody');
      expect(await reader('| cat'), 'pipe');
      expect(await reader('> "${p.join(dir.path, 'file')}"'), 'nobody');
    }, skip: Platform.isWindows ? 'needs sh' : null);

    test('quarantine removed from a copied version', () async {
      final d = await Directory.systemTemp.createTemp('quarantine');
      addTearDown(() => d.delete(recursive: true));
      final f = File(p.join(d.path, 'MineSync.app', 'Contents', 'MacOS', 'minesync_desktop'));
      await f.create(recursive: true);
      final set = await Process.run('/usr/bin/xattr', [
        '-w',
        'com.apple.quarantine',
        '0081;00000000;Safari;',
        f.path,
      ]);
      expect(set.exitCode, 0, reason: '${set.stderr}');
      await clearQuarantine(d.path);
      final get = await Process.run('/usr/bin/xattr', ['-p', 'com.apple.quarantine', f.path]);
      expect(get.exitCode, isNot(0), reason: 'still quarantined: ${get.stdout}');
    }, skip: Platform.isMacOS ? false : 'macOS only (runs in CI)');
  });
}
