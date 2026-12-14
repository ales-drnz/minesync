import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:ms_log/ms_log.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('ms_log_'));
  tearDown(() {
    LogSystem.current?.close();
    tmp.deleteSync(recursive: true);
  });

  group('cartella dei log', () {
    test('per sistema, con la variabile che la sostituisce', () {
      expect(
        logDir({'LOCALAPPDATA': r'C:\Users\Ann\AppData\Local'}, os: 'windows'),
        r'C:\Users\Ann\AppData\Local\MineSync\logs',
      );
      expect(logDir({'HOME': '/Users/ann'}, os: 'macos'), '/Users/ann/Library/Logs/MineSync');
      expect(logDir({'HOME': '/home/ann'}, os: 'linux'), '/home/ann/.local/state/minesync/logs');
      expect(
        logDir({'HOME': '/home/ann', 'XDG_STATE_HOME': '/s'}, os: 'linux'),
        '/s/minesync/logs',
      );
      expect(logDir({'MINESYNC_LOG_DIR': '/x'}, os: 'linux'), '/x');
    });

    test('livello dalla variabile', () {
      expect(levelFromEnv({'MINESYNC_LOG_LEVEL': 'debug'}), Level.FINE);
      expect(levelFromEnv({'MINESYNC_LOG_LEVEL': 'warning'}), Level.WARNING);
      expect(levelFromEnv({'MINESYNC_LOG_LEVEL': 'boh'}), isNull);
      expect(levelFromEnv({}), isNull);
    });
  });

  group('redazione', () {
    final r = Redactor(home: r'C:\Users\Anna', names: ['Anna']);

    test('token, password, Bearer, JWT, bot Telegram', () {
      const jwt = 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0In0.dGhpc2lzYXNpZ25hdHVyZQ';
      final out = r(
        'token=abc123 password: "segreta" Authorization: Bearer sk-live-xyz123456 '
        '{"apiToken":"t0k3n"} $jwt https://api.telegram.org/bot123456789:AAHdqTcvCH1vGWJxfSeofSAs0K5PALDsaw/send',
      );
      for (final s in ['abc123', 'segreta', 'sk-live-xyz123456', 't0k3n', jwt, 'AAHdqTcvCH1v']) {
        expect(out, isNot(contains(s)), reason: s);
      }
      expect(out, contains(redacted));
    });

    test('cartella personale e nome utente, anche con / e in minuscolo', () {
      expect(r(r'C:\Users\Anna\AppData\x.json'), r'~\AppData\x.json');
      expect(r('C:/Users/Anna/MineSync'), '~/MineSync');
      expect(r(r'c:\users\anna\x'), r'~\x');
      expect(r('ciao anna, ciao Annalisa'), 'ciao <utente>, ciao Annalisa');
    });

    test('gli IP restano (servono per la rete)', () {
      expect(r('hub 10.147.17.5:7070'), 'hub 10.147.17.5:7070');
    });
  });

  group('file di log', () {
    test('righe JSON con processo, sessione, errore e stack; redatte', () {
      final s = LogSystem.start(
        process: 'app',
        dir: tmp.path,
        redactor: Redactor(home: '/home/anna'),
      );
      Logger(
        'sync.push',
      ).severe('push fallito in /home/anna/w', StateError('token=xyz'), StackTrace.current);
      final lines = File(s.path).readAsLinesSync();
      expect(lines, hasLength(1));
      final j = jsonDecode(lines.single) as Map<String, Object?>;
      expect(j['p'], 'app');
      expect(j['l'], 'SEVERE');
      expect(j['n'], 'sync.push');
      expect(j['s'], s.session);
      expect(j['m'], 'push fallito in ~/w');
      expect(j['e'], contains(redacted));
      expect(j['st'], isNotEmpty);
      expect(DateTime.parse(j['t']! as String).isUtc, isTrue);
      expect(s.recent().single.logger, 'sync.push');
    });

    test('id della richiesta dalla zona', () {
      final s = LogSystem.start(process: 'hub', dir: tmp.path);
      runZoned(() => Logger('http').info('GET /x'), zoneValues: {requestIdKey: 'abcd1234'});
      expect(s.recent().single.requestId, 'abcd1234');
    });

    test('rotazione per dimensione, al massimo keep file', () {
      final s = LogSystem.start(process: 'app', dir: tmp.path, maxBytes: 400, keep: 3);
      for (var i = 0; i < 40; i++) {
        Logger('x').info('riga $i ${'.' * 40}');
      }
      final names = tmp.listSync().map((e) => e.uri.pathSegments.last).toSet();
      expect(names, containsAll(['app.log', 'app.1.log', 'app.2.log']));
      expect(names, isNot(contains('app.3.log')));
      expect(File(s.path).lengthSync(), lessThan(800));
      // le righe più nuove si leggono ancora, in ordine
      final recent = readRecent(tmp.path, processes: ['app'], max: 5);
      expect(recent.last.message, startsWith('riga 39'));
    });

    test('un nuovo avvio con un file grande parte da un file nuovo', () {
      File('${tmp.path}/app.log').writeAsStringSync('x' * 2000);
      final s = LogSystem.start(process: 'app', dir: tmp.path, maxBytes: 4000);
      expect(File(s.path).lengthSync(), 0);
      expect(File('${tmp.path}/app.1.log').existsSync(), isTrue);
    });

    test('cartella non scrivibile: niente eccezioni, resta la memoria', () {
      final file = File('${tmp.path}/file')..writeAsStringSync('');
      final s = LogSystem.start(process: 'app', dir: '${file.path}/sotto');
      Logger('x').warning('ancora qui');
      expect(s.fileError, isNotNull);
      expect(s.recent().single.message, 'ancora qui');
    });
  });

  group('chiusura non pulita', () {
    test('marker rimasto: il prossimo avvio lo vede; chiusura pulita: no', () {
      final a = LogSystem.start(process: 'app', dir: tmp.path);
      expect(a.beginSession(version: '0.1.6'), isNull);
      // crash: nessun close()
      final b = LogSystem.start(process: 'app', dir: tmp.path);
      final prev = b.beginSession(version: '0.1.7');
      expect(prev, isNotNull);
      expect(prev!.version, '0.1.6');
      expect(prev.session, a.session);
      b.close();
      final c = LogSystem.start(process: 'app', dir: tmp.path);
      expect(c.beginSession(version: '0.1.7'), isNull);
    });
  });

  group('dettagli e pacchetto', () {
    test('Copia dettagli: intestazione, errore, ultime righe, redatti', () {
      LogSystem.start(process: 'app', dir: tmp.path);
      Logger('ui').info('aperto /home/anna/x');
      final text = detailsText(
        header: {'MineSync': '0.1.6', 'sistema': 'windows 11'},
        title: 'Push fallito',
        errorId: 'deadbeef',
        error: 'token=segreto',
        stack: StackTrace.fromString('#0 main (file:///home/anna/a.dart:1)'),
        recent: readRecent(tmp.path),
        redactor: Redactor(home: '/home/anna'),
      );
      expect(text, startsWith('```\nPush fallito\nrif. deadbeef\nMineSync: 0.1.6'));
      expect(text, contains('ui  aperto ~/x'));
      expect(text, isNot(contains('segreto')));
      expect(text, isNot(contains('/home/anna')));
      expect(text, endsWith('```'));
    });

    test('pacchetto zip con diagnostica, log ed extra, redatti', () async {
      LogSystem.start(process: 'app', dir: tmp.path);
      Logger('x').info('canary /home/anna/q');
      LogSystem.current!.close();
      final extra = File('${tmp.path}/launcher-extra.log')..writeAsStringSync('password=canary2\n');
      final out = await exportBundle(
        dir: tmp.path,
        header: {'MineSync': '0.1.6'},
        out: '${tmp.path}/out/diag.zip',
        extra: {'installazione/launcher.log': extra.path},
        redactor: Redactor(home: '/home/anna'),
      );
      final zip = ZipDecoder().decodeBytes(out.readAsBytesSync());
      final names = zip.files.map((f) => f.name).toSet();
      expect(names, containsAll(['diagnostica.txt', 'log/app.log', 'installazione/launcher.log']));
      final all = zip.files.map((f) => utf8.decode(f.content as List<int>)).join('\n');
      expect(all, contains('canary ~/q'));
      expect(all, isNot(contains('/home/anna')));
      expect(all, isNot(contains('canary2')));
    });
  });
}
