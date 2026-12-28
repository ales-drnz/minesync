// The modpack controller against the real in-process hub and a fake
// Modrinth: jar recognition on first use, applying (everything downloaded
// and verified first, then the normal upload), a failed download that does
// not touch the folder, queue while someone plays, updates, version change,
// player pack and official launcher profile.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/platform/platform.dart';
import 'package:minesync_desktop/src/state/app_state.dart';
import 'package:minesync_desktop/src/state/launcher_profile.dart';
import 'package:minesync_desktop/src/state/space_types.dart';
import 'package:minesync_hub/minesync_hub.dart';
import 'package:ms_core/ms_core.dart';
import 'package:ms_minecraft/ms_minecraft.dart';
import 'package:ms_modpack/io.dart';
import 'package:ms_modpack/ms_modpack.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:path/path.dart' as p;

import 'support/modpack_fakes.dart';
import 'support/space_fakes.dart';

Future<void> until(bool Function() ok, {Duration max = const Duration(seconds: 10)}) async {
  final sw = Stopwatch()..start();
  while (!ok()) {
    if (sw.elapsed > max) throw TimeoutException('condizione non raggiunta');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

const _create = 'AAAAAAAA';
const _balm = 'BBBBBBBB';
const _way = 'CCCCCCCC';

FakeModrinth _modrinth() => FakeModrinth()
  ..addProject(projectJson(_create, title: 'Create'), [
    versionJson(id: 'AV100000', project: _create, number: '6.0.6', filename: 'create-6.0.6.jar'),
    versionJson(
      id: 'AV200000',
      project: _create,
      number: '6.0.8',
      date: '2026-03-01T00:00:00Z',
      filename: 'create-6.0.8.jar',
    ),
    versionJson(
      id: 'AV300000',
      project: _create,
      number: '6.1.0',
      game: ['1.21.4'],
      date: '2026-04-01T00:00:00Z',
      filename: 'create-6.1.0.jar',
    ),
  ])
  ..addProject(projectJson(_balm, title: 'Balm'), [
    versionJson(id: 'BV100000', project: _balm, number: '21.0.46', filename: 'balm-21.0.46.jar'),
  ])
  ..addProject(projectJson(_way, title: 'Waystones'), [
    versionJson(
      id: 'CV100000',
      project: _way,
      number: '21.1.25',
      filename: 'waystones-21.1.25.jar',
      deps: [dep(_balm)],
    ),
  ]);

/// Fake probes with real futures: SynchronousFuture.catchError never
/// finishes, and the load re-reads the folder with catchError.
class _AsyncProbe extends FakeLocalProbe {
  const _AsyncProbe({super.scans});

  @override
  Future<LocalScan> scan(String folder) => Future.value(scans[folder] ?? const LocalScan());

  @override
  Future<List<JavaRuntime>> java({String? serverRoot}) async => sampleJavas;
}

void main() {
  late Directory tmp;
  late Hub hub;
  late AppState app;
  late FakeModrinth mr;
  late FakeTransport transport;
  late FakeTools tools;
  late String folder;
  late String id;

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('ms_modpack');
    hub = await Hub.start(
      HubConfig(
        dataDir: '${tmp.path}/data',
        address: InternetAddress.loopbackIPv4,
        port: 0,
        devUser: 'alice',
        admins: const ['alice'],
        keepAlive: const Duration(milliseconds: 200),
      ),
      log: (_) {},
    );
    mr = _modrinth();
    transport = FakeTransport(mr.routes);
    tools = FakeTools(downloadsDir: '${tmp.path}/downloads');
    Directory(tools.downloadsDir).createSync();
    app = AppState(
      AppDeps(
        configDir: '${tmp.path}/config',
        platform: PlatformServices.inert(),
        pollEvery: const Duration(milliseconds: 300),
        retryEvery: const Duration(milliseconds: 200),
        // the worlds folder inside the temporary folder, never the real one
        env: {'HOME': tmp.path},
        modpack: fakeModpackEnv(transport: transport, tools: tools),
      ),
    );
    await app.connectTo('127.0.0.1:${hub.port}');
    id = (await app.createSpace('Survival', Profile.minecraft)).id;
    folder = p.join(tmp.path, 'survival');
    app.localProbe = _AsyncProbe(
      scans: {
        folder: LocalScan(
          exists: true,
          layout: ServerLayout(
            workDir: folder,
            label: 'Fabric',
            mcVersion: '1.21.1',
            loader: 'fabric',
            loaderVersion: '0.16.14',
          ),
        ),
      },
    );
    await app.spaceState(id).linkTo(folder);
  });

  tearDown(() async {
    app.dispose();
    await hub.close();
    tmp.deleteSync(recursive: true);
  });

  void put(String rel, List<int> bytes) {
    final f = File(p.join(folder, rel));
    f.parent.createSync(recursive: true);
    f.writeAsBytesSync(bytes);
  }

  List<String> files() =>
      [
          for (final e in Directory(folder).listSync(recursive: true))
            if (e is File) p.relative(e.path, from: folder).replaceAll(r'\', '/'),
        ]
        ..removeWhere((f) => f.startsWith('.minesync'))
        ..sort();

  test(
    'first use: jars recognized by SHA-1 become Modrinth mods, the others manual entries',
    () async {
      put('mods/create-6.0.6.jar', fakeJar('create-6.0.6.jar'));
      put('mods/home.jar', utf8.encode('fatta in casa'));
      put('client-overrides/mods/zoom.jar', utf8.encode('zoom'));
      final mp = app.modpack(id);
      await mp.load();
      expect(mp.phase, PackPhase.ready);
      expect(mp.packIsNew, isTrue);
      final b = mp.base!;
      expect(b.mcVersion, '1.21.1');
      expect(b.loader, Loader.fabric);
      final create = b.byProject(_create)!;
      expect(create.source, PackSource.modrinth);
      expect(create.versionId, 'AV100000');
      expect(create.name, 'Create');
      expect(create.side, PackSide.both);
      final home = b.byPath('mods/home.jar')!;
      expect(home.source, PackSource.manual);
      expect(home.side, PackSide.server, reason: 'server only by default');
      expect(b.byPath('mods/zoom.jar')!.side, PackSide.client);
      // the pack file is not written yet: it is written when applying
      expect(File(p.join(folder, packFileName)).existsSync(), isFalse);
      expect(mp.changeCount, 1);
    },
  );

  test(
    'apply: dependencies added, mod turned off, pack written and new generation on the hub',
    () async {
      put('mods/create-6.0.6.jar', fakeJar('create-6.0.6.jar'));
      put('mods/home.jar', utf8.encode('fatta in casa'));
      final mp = app.modpack(id);
      await mp.load();
      final plan = await mp.planAddition(_way);
      expect(plan.ok, isTrue);
      expect(plan.dependencies.map((m) => m.projectId), [_balm]);
      mp
        ..add(plan)
        ..toggle('path:mods/home.jar');
      expect(mp.changes!.added, hasLength(2));
      final r = await mp.apply();
      expect(r, isA<ApplyDone>().having((d) => d.n, 'n', 1));
      expect(files(), [
        'minesync-pack.json',
        'mods/balm-21.0.46.jar',
        'mods/create-6.0.6.jar',
        'mods/home.jar.disabled',
        'mods/waystones-21.1.25.jar',
      ]);
      final g = await app.client!.generation(id);
      expect(g.n, 1);
      expect(g.manifest.files.keys, contains('minesync-pack.json'));
      expect(mp.dirty, isFalse);
      expect(mp.packIsNew, isFalse);
      final onDisk = await readPackFile(folder);
      expect(onDisk!.byProject(_way)!.versionId, 'CV100000');
      expect(onDisk.byPath('mods/home.jar')!.disabled, isTrue);
    },
  );

  test('first setup with an update: the old jar goes away', () async {
    put('mods/create-6.0.6.jar', fakeJar('create-6.0.6.jar'));
    put('mods/home.jar', utf8.encode('fatta in casa'));
    final mp = app.modpack(id);
    await mp.load();
    expect(mp.packIsNew, isTrue);
    await mp.checkUpdates();
    mp.updateAll();
    final r = await mp.apply();
    expect(r, isA<ApplyDone>(), reason: r is ApplyFailed ? '${r.reason} ${r.error}' : '$r');
    // two versions of the same mod do not start: only the new one stays
    expect(files(), ['minesync-pack.json', 'mods/create-6.0.8.jar', 'mods/home.jar']);
  });

  test('after applying, the updates of untouched mods remain', () async {
    put('mods/create-6.0.6.jar', fakeJar('create-6.0.6.jar'));
    put('mods/home.jar', utf8.encode('fatta in casa'));
    final mp = app.modpack(id);
    await mp.load();
    await mp.checkUpdates();
    expect(mp.pendingUpdates.map((u) => u.mod.key), ['mr:$_create']);
    // only another change is applied: Create is still to be updated
    mp.toggle('path:mods/home.jar');
    expect(await mp.apply(), isA<ApplyDone>());
    expect(mp.pendingUpdates.map((u) => u.mod.key), ['mr:$_create']);
    // updated: it disappears
    mp.updateAll();
    expect(await mp.apply(), isA<ApplyDone>());
    expect(mp.pendingUpdates, isEmpty);
  });

  test('failed download: the folder does not change and nothing goes to the hub', () async {
    put('mods/create-6.0.6.jar', fakeJar('create-6.0.6.jar'));
    final mp = app.modpack(id);
    await mp.load();
    final before = files();
    final plan = await mp.planAddition(_way);
    mp.add(plan);
    // the CDN loses Balm's file
    mr.cdn.removeWhere((k, _) => k.contains(_balm));
    final r = await mp.apply();
    expect(r, isA<ApplyFailed>().having((f) => f.reason, 'reason', 'download'));
    expect(files(), before);
    expect(Directory(p.join(folder, modpackTmpDir)).existsSync(), isFalse);
    expect((await app.client!.generation(id)).n, 0);
    expect(mp.dirty, isTrue, reason: 'the changes stay ready');
  });

  test('S8 Apply holds the hub lock: nobody starts playing while the mods change', () async {
    put('mods/create-6.0.6.jar', fakeJar('create-6.0.6.jar'));
    final mp = app.modpack(id);
    await mp.load();
    mp.add(await mp.planAddition(_way));
    // the downloads wait here, with Apply under way
    final reached = Completer<void>();
    final gate = Completer<void>();
    transport.before = (req) async {
      if (req.url.host != 'cdn.modrinth.com') return;
      if (!reached.isCompleted) reached.complete();
      await gate.future;
    };
    final applying = mp.apply();
    await reached.future;
    expect(app.prefetching, isNull);
    final other = HubClient(Uri.parse('http://127.0.0.1:${hub.port}/'));
    addTearDown(other.close);
    await expectLater(
      other.acquireLock(id, const LockInfo(client: 'test', action: 'play')),
      throwsA(isA<ApiError>().having((e) => e.code, 'code', ErrorCode.locked)),
    );
    gate.complete();
    final r = await applying;
    expect(r, isA<ApplyDone>(), reason: r is ApplyFailed ? '${r.reason} ${r.error}' : '$r');
    expect(app.space(id)!.lock, isNull, reason: 'released at the end');
    expect(mp.locked, isFalse);
  });

  test('Play over one\'s own Apply does not start: the folder is in use', () async {
    put('mods/create-6.0.6.jar', fakeJar('create-6.0.6.jar'));
    final mp = app.modpack(id);
    await mp.load();
    mp.add(await mp.planAddition(_way));
    final reached = Completer<void>();
    final gate = Completer<void>();
    transport.before = (req) async {
      if (req.url.host != 'cdn.modrinth.com') return;
      if (!reached.isCompleted) reached.complete();
      await gate.future;
    };
    final applying = mp.apply();
    await reached.future;
    await app.refreshSpaces();
    final own = app.space(id)!.lock!;
    expect(own.info.action, 'push');
    await expectLater(app.play(id, force: true, expect: own), throwsStateError);
    expect(app.session, isNull);
    await app.refreshSpaces();
    expect(app.space(id)!.lock, isNotNull);
    gate.complete();
    expect(await applying, isA<ApplyDone>());
  });

  test('while someone plays: apply refused, queued and applied when it frees up', () async {
    put('mods/create-6.0.6.jar', fakeJar('create-6.0.6.jar'));
    final mp = app.modpack(id);
    await mp.load();
    mp.toggle('mr:$_create');
    final other = HubClient(Uri.parse('http://127.0.0.1:${hub.port}/'));
    addTearDown(other.close);
    final lock = await other.acquireLock(id, const LockInfo(client: 'test', action: 'play'));
    await app.refreshSpaces();
    expect(mp.locked, isTrue);
    final r = await mp.apply();
    expect(r, isA<ApplyFailed>().having((f) => f.reason, 'reason', 'locked'));
    expect(files(), ['mods/create-6.0.6.jar']);
    mp.queueApply(true);
    expect(mp.queued, isTrue);
    expect(mp.applyState, isA<ApplyQueued>());
    await other.releaseLock(id, lock.token);
    await app.refreshSpaces();
    await until(() => mp.applyState is ApplyDone);
    expect(files(), ['minesync-pack.json', 'mods/create-6.0.6.jar.disabled']);
    final notes = app.deps.platform.notifications as InertNotifications;
    expect(notes.shown.map((n) => n.$2), contains(contains('modifiche')));
  });

  test('applying while the prefetch runs: it waits for it instead of failing', () async {
    put('mods/create-6.0.6.jar', fakeJar('create-6.0.6.jar'));
    final sp = app.spaceState(id);
    expect(await sp.push(), isNotNull);
    // another one starts from there and uploads a new version: this copy stays
    // behind
    final other = HubClient(Uri.parse('http://127.0.0.1:${hub.port}/'));
    addTearDown(other.close);
    final dir = p.join(tmp.path, 'altro');
    await SyncEngine(other, id, dir).pull();
    File(p.join(dir, 'world', 'level.dat'))
      ..createSync(recursive: true)
      ..writeAsStringSync('mondo');
    final lock = await other.acquireLock(id, const LockInfo(client: 'test'));
    await SyncEngine(other, id, dir).push(lock: lock);
    await other.releaseLock(id, lock.token);
    await app.refreshSpaces();
    expect(sp.upToDate, isFalse);
    final mp = app.modpack(id);
    await mp.load();
    mp.toggle('mr:$_create');
    // the prefetch started with the same unlock, then the apply
    unawaited(sp.pull(background: true));
    final r = await mp.apply();
    expect(r, isA<ApplyDone>(), reason: r is ApplyFailed ? '${r.reason} ${r.error}' : '$r');
    expect(files(), containsAll(['mods/create-6.0.6.jar.disabled', 'world/level.dat']));
  });

  test('prepared changes and queue survive closing the app', () async {
    put('mods/create-6.0.6.jar', fakeJar('create-6.0.6.jar'));
    final mp = app.modpack(id);
    await mp.load();
    final other = HubClient(Uri.parse('http://127.0.0.1:${hub.port}/'));
    addTearDown(other.close);
    await other.acquireLock(id, const LockInfo(client: 'test', action: 'play'));
    await app.refreshSpaces();
    mp
      ..toggle('mr:$_create')
      ..queueApply(true);
    final count = mp.changeCount;
    expect(mp.queued, isTrue);
    // the same configuration reopened (app closed and reopened)
    final again = AppState(
      AppDeps(
        configDir: '${tmp.path}/config',
        platform: PlatformServices.inert(),
        pollEvery: const Duration(milliseconds: 300),
        retryEvery: const Duration(milliseconds: 200),
        env: {'HOME': tmp.path},
        modpack: fakeModpackEnv(transport: transport, tools: tools),
      ),
    );
    addTearDown(again.dispose);
    await again.connectTo('127.0.0.1:${hub.port}');
    again.localProbe = app.localProbe;
    final mp2 = again.modpack(id);
    await again.spaceState(id).refresh();
    await mp2.load();
    expect(mp2.changeCount, count);
    expect(mp2.queued, isTrue);
    expect(mp2.draft!.byKey('mr:$_create')!.disabled, isTrue);
    // discarded: the file disappears and another reopening starts clean
    mp2.discard();
    expect(File(p.join(tmp.path, 'config', 'modpack', '$id.draft.json')).existsSync(), isFalse);
  });

  test('updates: «Aggiorna tutte» puts the new version in the changes', () async {
    put('mods/create-6.0.6.jar', fakeJar('create-6.0.6.jar'));
    final mp = app.modpack(id);
    await mp.load();
    await mp.checkUpdates();
    final u = mp.pendingUpdates.single;
    expect(u.status, UpdateStatus.available);
    expect(u.latest!.versionNumber, '6.0.8');
    mp.updateAll();
    expect(mp.updateQueued('mr:$_create'), isTrue);
    expect(mp.changes!.updated.single.$2.versionId, 'AV200000');
  });

  test(
    'version change: the ready ones move to the new version, the blocked ones drop out',
    () async {
      put('mods/create-6.0.6.jar', fakeJar('create-6.0.6.jar'));
      put('mods/balm-21.0.46.jar', fakeJar('balm-21.0.46.jar'));
      final mp = app.modpack(id);
      await mp.load();
      final r = await mp.checkRetarget('1.21.4', Loader.fabric, '0.16.14');
      expect(r.ready.map((e) => e.mod.projectId), [_create]);
      expect(r.blocked.map((e) => e.mod.projectId), [_balm]);
      mp.retarget(r);
      final d = mp.draft!;
      expect(d.mcVersion, '1.21.4');
      expect(d.byProject(_create)!.versionId, 'AV300000');
      expect(d.byProject(_balm), isNull);
      expect(mp.changes!.mcVersion, ('1.21.1', '1.21.4'));
    },
  );

  test('Modrinth unreachable: the mods stay, the search says why it is empty', () async {
    put('mods/create-6.0.6.jar', fakeJar('create-6.0.6.jar'));
    final mp = app.modpack(id);
    await mp.load();
    transport.offline = true;
    await mp.search('waystones');
    expect(mp.modrinthDown, isTrue);
    expect(mp.results, isEmpty);
    expect(mp.base!.mods, hasLength(1));
    transport.offline = false;
    mr.hits.add(hitJson(_way, title: 'Waystones'));
    await mp.retryModrinth();
    expect(mp.modrinthDown, isFalse);
    expect(mp.results.single.fits, isTrue);
  });

  test('player pack: .mrpack in the Download folder and generation remembered', () async {
    put('mods/create-6.0.6.jar', fakeJar('create-6.0.6.jar'));
    final mp = app.modpack(id);
    await mp.load();
    mp.toggle('mr:$_create');
    mp.toggle('mr:$_create');
    // the new pack is written when applying: then the copy is at the head
    await mp.apply();
    expect(mp.clientReady, isTrue);
    final out = await mp.exportMrpack();
    expect(out, p.join(tools.downloadsDir, 'Survival-1.mrpack'));
    final imp = await readMrpackFile(out!);
    expect(imp.index.files.single.path, 'mods/create-6.0.6.jar');
    expect(mp.clientInstall!.n, 1);
    expect(mp.clientSnapshot, mp.base);
  });

  test(
    'official launcher profile: file copy, profile with its own folder, mods verified',
    () async {
      final launcher = Directory(p.join(tmp.path, '.minecraft'))..createSync();
      final profiles = File(p.join(launcher.path, launcherProfilesFile))
        ..writeAsStringSync(
          jsonEncode({
            'profiles': {
              'abc': {'name': 'Mio', 'type': 'custom', 'lastVersionId': '1.21.1'},
            },
            'settings': {'keepLauncherOpen': true},
          }),
        );
      transport.routes['GET meta.fabricmc.net/v2/versions/loader/1.21.1/0.16.14/profile/json'] =
          (_) => jsonRes({
            'id': 'x',
            'inheritsFrom': '1.21.1',
            'mainClass': 'net.fabricmc.loader.Main',
          });
      final pack = Pack(
        name: 'Survival',
        mcVersion: '1.21.1',
        loader: Loader.fabric,
        loaderVersion: '0.16.14',
        mods: [
          PackMod(
            path: 'mods/create-6.0.6.jar',
            name: 'Create',
            sha1: sha1Of(fakeJar('create-6.0.6.jar')),
            sha512: sha512Of(fakeJar('create-6.0.6.jar')),
            size: fakeJar('create-6.0.6.jar').length,
            side: PackSide.both,
            source: PackSource.modrinth,
            projectId: _create,
            versionId: 'AV100000',
            downloads: [
              'https://cdn.modrinth.com/data/$_create/versions/AV100000/create-6.0.6.jar',
            ],
          ),
        ],
      );
      final plan = planClientPack(pack, const [], versionId: '3');
      final r = await createLauncherProfile(
        launcherDir: launcher.path,
        spaceId: 'survival',
        displayName: 'Survival',
        plan: plan,
        serverRoot: folder,
        dl: app.modpackEnv.downloader,
        now: sampleNow,
      );
      expect(r.versionId, 'fabric-loader-0.16.14-1.21.1');
      expect(File(r.backup).existsSync(), isTrue);
      final j = jsonDecode(profiles.readAsStringSync()) as Map<String, Object?>;
      final all = j['profiles']! as Map<String, Object?>;
      expect(all.keys, containsAll(['abc', 'minesync-survival']));
      final prof = all['minesync-survival']! as Map<String, Object?>;
      expect(prof['name'], 'MineSync (Survival)');
      expect(prof['lastVersionId'], 'fabric-loader-0.16.14-1.21.1');
      expect(prof['gameDir'], p.join(launcher.path, 'minesync', 'survival'));
      expect((j['settings']! as Map)['keepLauncherOpen'], isTrue);
      expect(
        File(p.join(r.gameDir, 'mods', 'create-6.0.6.jar')).readAsBytesSync(),
        fakeJar('create-6.0.6.jar'),
      );
      final vj = File(p.join(launcher.path, 'versions', r.versionId, '${r.versionId}.json'));
      expect((jsonDecode(vj.readAsStringSync()) as Map)['id'], r.versionId);
      // without a launcher nothing is written
      await expectLater(
        createLauncherProfile(
          launcherDir: p.join(tmp.path, 'nessuno'),
          spaceId: 'survival',
          displayName: 'Survival',
          plan: plan,
          serverRoot: folder,
          dl: app.modpackEnv.downloader,
          now: sampleNow,
        ),
        throwsA(isA<LauncherProfileError>().having((e) => e.reason, 'reason', 'noLauncher')),
      );
    },
  );

  test('new server from scratch: nothing on the hub before the first upload, then #1', () async {
    final c = app.newServer
      ..name = 'Avventura'
      ..origin = NsOrigin.scratch
      ..mc = '1.21.1'
      ..loader = Loader.vanilla;
    c.debugSet(javas: sampleJavas);
    transport.routes['GET piston-meta.mojang.com/mc/game/version_manifest_v2.json'] = (_) =>
        jsonRes({
          'latest': {'release': '1.21.1'},
          'versions': [
            {
              'id': '1.21.1',
              'type': 'release',
              'url': 'https://piston-meta.mojang.com/v1/packages/x/1.21.1.json',
              'sha1': sha1Of(utf8.encode(jsonEncode(_mcJson))),
              'releaseTime': '2024-08-08T00:00:00+00:00',
            },
          ],
        });
    // first attempt: the version JSON is not there
    final before = (await app.client!.spaces()).length;
    await c.acceptAndCreate();
    expect(c.failed, NsTask.server);
    expect(
      (await app.client!.spaces()).length,
      before,
      reason: 'nothing left half-done on the hub',
    );
    transport.routes['GET piston-meta.mojang.com/v1/packages/x/1.21.1.json'] = (_) =>
        HttpRes.bytes(200, utf8.encode(jsonEncode(_mcJson)));
    transport.routes['GET piston-data.mojang.com/server.jar'] = (_) =>
        HttpRes.bytes(200, _serverJar);
    await c.create();
    expect(c.failed, isNull, reason: '${c.error}');
    expect(c.done, isTrue);
    expect(c.firstGeneration, 1);
    final dest = app.defaultFolderFor(c.created!.id);
    expect(File(p.join(dest, 'server.jar')).existsSync(), isTrue);
    expect(File(p.join(dest, 'eula.txt')).readAsStringSync(), contains('eula=true'));
    expect(app.config.prefs['server.${c.created!.id}.xmx'], 6 * 1024);
  });
}

final _serverJar = utf8.encode('server-jar');
final _mcJson = {
  'downloads': {
    'server': {
      'url': 'https://piston-data.mojang.com/server.jar',
      'sha1': sha1Of(_serverJar),
      'size': _serverJar.length,
    },
  },
  'javaVersion': {'majorVersion': 21},
};
