import 'dart:io';

import 'package:ms_minecraft/ms_minecraft.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support/fixtures.dart';

/// Fake Java: an sh script that prints the `-version` banner on stderr and,
/// if [marker] is given, leaves a trace when it is run.
String fakeJava(
  String path, {
  String version = '17.0.9',
  String vm = 'OpenJDK 64-Bit Server VM',
  String? marker,
  String extra = '',
}) {
  File(path).parent.createSync(recursive: true);
  File(path).writeAsStringSync(
    '#!/bin/sh\n'
    '${marker == null ? '' : 'touch "$marker"\n'}'
    '$extra'
    'echo \'openjdk version "$version" 2023-10-17\' >&2\n'
    'echo \'$vm (build $version, mixed mode)\' >&2\n',
  );
  Process.runSync('chmod', ['755', path]);
  return path;
}

String get _exe => Platform.isWindows ? 'java.exe' : 'java';

void main() {
  test('B-SESSION-27 major from the Java version string', () {
    const cases = {
      '1.8.0_501': 8,
      '17.0.9': 17,
      '21': 21,
      '21.0.1+12': 21,
      '11.0.20.1': 11,
      '24-ea': 24, // early access: it used to be discarded
      '25-ea+3': 25,
      '1.8.0-ea': 8,
      '17-internal': 17,
      '': 0,
      'garbage': 0,
    };
    for (final MapEntry(key: v, value: want) in cases.entries) {
      expect(javaMajor(v), want, reason: v);
    }
  });

  group('B-SESSION-28 a java inside the server folder is not run', () {
    // Holds on every system: the pack's runtime is reported as found but not
    // verified, with the version read from the `release` file.
    test('runtime bundled in the pack: found, not verified, version from release', () async {
      final server = mk(tempDir(), {
        'jre/bin/$_exe': 'non un vero eseguibile',
        'jre/release': 'IMPLEMENTOR="Eclipse Adoptium"\nJAVA_VERSION="17.0.2"\n',
        'jdk-21/bin/$_exe': 'nemmeno questo',
        'server.properties': '',
      });
      _chmodX([p.join(server, 'jre', 'bin', _exe), p.join(server, 'jdk-21', 'bin', _exe)]);
      final found = await findJavaRuntimes(
        serverRoot: server,
        env: const {'PATH': ''},
        includeInstallDirs: false,
      );
      expect(found, hasLength(2));
      final jre = found.firstWhere((j) => j.path == p.join(server, 'jre', 'bin', _exe));
      expect(jre.insideServer, isTrue);
      expect(jre.verified, isFalse);
      expect(jre.version, '17.0.2');
      expect(jre.major, 17);
      final jdk = found.firstWhere((j) => j.path == p.join(server, 'jdk-21', 'bin', _exe));
      expect(jdk.verified, isFalse);
      expect(jdk.major, 0, reason: 'without release the version stays unknown');
    });

    test('pack runtime without execute permission: not offered (POSIX)', () async {
      // happens with packs copied from Windows or extracted from a zip
      final server = mk(tempDir(), {
        'runtime-linux/bin/java': 'non eseguibile',
        'runtime-linux/release': 'JAVA_VERSION="21.0.5"\n',
      });
      final found = await findJavaRuntimes(
        serverRoot: server,
        env: const {'PATH': ''},
        includeInstallDirs: false,
      );
      expect(found, isEmpty);
      _chmodX([p.join(server, 'runtime-linux', 'bin', 'java')]);
      final again = await findJavaRuntimes(
        serverRoot: server,
        env: const {'PATH': ''},
        includeInstallDirs: false,
      );
      expect(again.single.major, 21);
    }, skip: Platform.isWindows ? 'Windows has no execute bit' : false);

    test('neither bundled in the pack nor from PATH nor from JAVA_HOME', () async {
      final marker = p.join(tempDir(), 'eseguito');
      final server = tempDir();
      fakeJava(p.join(server, 'jre', 'bin', 'java'), marker: marker);
      // picked by hand inside the folder: it arrives through PATH and JAVA_HOME
      fakeJava(p.join(server, 'tools', 'bin', 'java'), marker: marker);
      fakeJava(p.join(server, 'home', 'bin', 'java'), marker: marker);
      // and one outside, which does get verified
      final outside = fakeJava(p.join(tempDir(), 'jdk', 'bin', 'java'), version: '21.0.1');
      final found = await findJavaRuntimes(
        serverRoot: server,
        env: {
          'PATH': '${p.join(server, 'tools', 'bin')}:${p.dirname(outside)}',
          'JAVA_HOME': p.join(server, 'home'),
        },
        includeInstallDirs: false,
      );
      expect(File(marker).existsSync(), isFalse, reason: 'a java from the folder was run');
      final inside = found.where((j) => j.insideServer).toList();
      expect(inside.map((j) => j.path).toSet(), {
        p.join(server, 'jre', 'bin', 'java'),
        p.join(server, 'tools', 'bin', 'java'),
        p.join(server, 'home', 'bin', 'java'),
      });
      expect(inside.every((j) => !j.verified), isTrue);
      final verified = found.singleWhere((j) => !j.insideServer);
      expect(verified.path, outside);
      expect(verified.verified, isTrue);
      expect(verified.major, 21);
      // pack ones first
      expect(found.first.insideServer, isTrue);
    }, testOn: '!windows');

    test('a symlink outside that points inside the folder is not run', () async {
      final marker = p.join(tempDir(), 'eseguito');
      final server = tempDir();
      final real = fakeJava(p.join(server, 'runtime', 'bin', 'java'), marker: marker);
      final binDir = Directory(p.join(tempDir(), 'bin'))..createSync();
      Link(p.join(binDir.path, 'java')).createSync(real);
      final found = await findJavaRuntimes(
        serverRoot: server,
        env: {'PATH': binDir.path},
        includeInstallDirs: false,
      );
      expect(File(marker).existsSync(), isFalse);
      expect(found, hasLength(1), reason: 'same runtime, deduplicated on the real path');
      expect(found.single.verified, isFalse);
    }, testOn: '!windows');
  });

  group('searching for runtimes outside the folder', () {
    test('JAVA_HOME and PATH, sorted by major, deduplicated', () async {
      final a = fakeJava(p.join(tempDir(), 'jdk17', 'bin', 'java'));
      final b = fakeJava(p.join(tempDir(), 'jdk21', 'bin', 'java'), version: '21.0.1');
      final c = fakeJava(p.join(tempDir(), 'jdk8', 'bin', 'java'), version: '1.8.0_392');
      // same version as a in another folder: a duplicate
      final dup = fakeJava(p.join(tempDir(), 'copia', 'bin', 'java'));
      final found = await findJavaRuntimes(
        env: {
          'JAVA_HOME': p.dirname(p.dirname(a)),
          'PATH': [p.dirname(c), p.dirname(b), p.dirname(dup), p.dirname(a)].join(':'),
        },
        includeInstallDirs: false,
      );
      expect(found.map((j) => j.path), [b, a, c]);
      expect(found.map((j) => j.major), [21, 17, 8]);
      expect(found.every((j) => j.verified && !j.insideServer && j.bits == 64), isTrue);
    }, testOn: '!windows');

    test('broken, silent or slow runtimes are discarded', () async {
      final broken = p.join(tempDir(), 'broken', 'bin', 'java');
      File(broken)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('#!/bin/sh\necho boom >&2\nexit 1\n');
      Process.runSync('chmod', ['755', broken]);
      final mute = p.join(tempDir(), 'mute', 'bin', 'java');
      File(mute)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('#!/bin/sh\necho ciao\n');
      Process.runSync('chmod', ['755', mute]);
      final slow = fakeJava(p.join(tempDir(), 'slow', 'bin', 'java'), extra: 'sleep 20\n');
      final notExec = p.join(tempDir(), 'noexec', 'bin', 'java');
      File(notExec)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('niente');
      final good = fakeJava(p.join(tempDir(), 'good', 'bin', 'java'));
      final sw = Stopwatch()..start();
      final found = await findJavaRuntimes(
        env: {
          'PATH': [broken, mute, slow, notExec, good].map(p.dirname).join(':'),
        },
        includeInstallDirs: false,
        timeout: const Duration(milliseconds: 800),
      );
      expect(found.map((j) => j.path), [good]);
      expect(sw.elapsed, lessThan(const Duration(seconds: 10)));
    }, testOn: '!windows');

    test('typical install folders under the home', () async {
      final home = tempDir();
      final jdk = fakeJava(
        p.join(home, '.jdks', 'temurin-21.0.1', 'bin', 'java'),
        version: '21.0.1',
      );
      final found = await findJavaRuntimes(env: {'HOME': home, 'PATH': ''});
      expect(found.map((j) => j.path), contains(jdk));
    }, testOn: 'linux || mac-os');

    test('probeJava recognizes a 32-bit JVM', () async {
      final j32 = fakeJava(
        p.join(tempDir(), 'j32', 'bin', 'java'),
        version: '1.8.0_392',
        vm: 'Java HotSpot(TM) Client VM',
      );
      final r = await probeJava(j32);
      expect(r, isNotNull);
      expect(r!.major, 8);
      expect(r.bits, 32);
      expect(r.home, p.join(p.dirname(p.dirname(j32))));
      expect(await probeJava(p.join(tempDir(), 'manca')), isNull);
    }, testOn: '!windows');
  });

  group('B-SESSION-29 runtime choice', () {
    const j17 = JavaRuntime(path: '/x/java17', major: 17, version: '17.0.9', verified: true);
    const j21 = JavaRuntime(path: '/x/java21', major: 21, version: '21', verified: true);
    const j8 = JavaRuntime(path: '/x/java8', major: 8, version: '1.8.0_392', verified: true);

    test('the required major even if another comes first', () {
      expect(pickJava([j21, j17], requiredJava('1.20.1')), same(j17));
    });

    test('a newer one is better than an older one', () {
      expect(pickJava([j8, j21], 17), same(j21));
      expect(pickJava([j8], 17), same(j8), reason: "l'ultima risorsa: il chiamante avvisa");
    });

    test('32-bit penalized, on a tie the pack runtime wins', () {
      const j17x32 = JavaRuntime(
        path: '/x/j17-32',
        major: 17,
        version: '17',
        verified: true,
        bits: 32,
      );
      expect(pickJava([j17x32, j21], 17), same(j21));
      const bundled = JavaRuntime(
        path: '/s/jre/bin/java',
        major: 17,
        version: '17.0.2',
        insideServer: true,
      );
      expect(pickJava([j17, bundled], 17), same(bundled));
    });

    test('unknown version: better than one too old, worse than a good one', () {
      const unknown = JavaRuntime(
        path: '/s/jdk/bin/java',
        major: 0,
        version: '',
        insideServer: true,
      );
      expect(pickJava([j8, unknown], 17), same(unknown));
      expect(pickJava([unknown, j21], 17), same(j21));
    });

    test('unknown Minecraft: the pack runtime, otherwise the most recent', () {
      const bundled = JavaRuntime(
        path: '/s/jre/bin/java',
        major: 0,
        version: '',
        insideServer: true,
      );
      expect(pickJava([j8, j21, bundled], 0), same(bundled));
      expect(pickJava([j8, j17, j21], 0), same(j21));
    });

    test('empty list: null', () {
      expect(pickJava(const [], 17), isNull);
    });

    test('containment on normalized paths', () {
      final dir = tempDir();
      final cases = {
        p.join(dir, 'jre', 'bin', 'java'): true,
        dir: true,
        p.join(dir, 'jre', '..', 'jre'): true,
        p.join(dir, '..', 'altro'): false,
        p.join('${dir}x', 'java'): false,
        '': false,
      };
      for (final MapEntry(key: path, value: want) in cases.entries) {
        expect(isInside(path, dir), want, reason: path);
      }
      expect(isInside(dir, ''), isFalse);
    });
  });
}

/// Makes [paths] executable (POSIX; not needed on Windows).
void _chmodX(List<String> paths) {
  if (Platform.isWindows) return;
  // under load starting chmod can fail silently: retry
  ProcessResult? r;
  for (var i = 0; i < 3; i++) {
    r = Process.runSync('chmod', ['+x', ...paths]);
    if (r.exitCode == 0) return;
  }
  throw StateError('chmod (uscita ${r!.exitCode}): ${r.stderr}');
}
