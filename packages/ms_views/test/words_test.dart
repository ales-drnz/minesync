// The rules without a widget: states, filters, addresses, disk, names.
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart';

import 'support/support.dart';

void main() {
  test('the state of a server for whoever looks', () {
    LockView of(LockHolder? l, {Me? me = alice}) => LockView.of(server(held: l), me: me);
    expect(of(null), LockView.free);
    expect(of(lock()), LockView.playing);
    expect(of(lock(who: alice)), LockView.mine);
    // without a reader nothing is theirs
    expect(of(lock(who: alice), me: null), LockView.playing);
    // an upload is not a game, whoever does it
    expect(of(lock(upload: true)), LockView.uploading);
    expect(of(lock(who: alice, upload: true)), LockView.uploading);
    // no signal comes before all the rest
    expect(of(lock(stale: true, upload: true)), LockView.stale);
    expect(of(lock(who: alice, stale: true)), LockView.stale);
    expect(
      {
        for (final v in LockView.values)
          if (v.isOpen) v,
      },
      {LockView.playing, LockView.mine},
    );
  });

  test('the line of the navigation', () {
    String line(LockHolder? l, {bool italian = false}) {
      final s = server(held: l);
      return LockView.of(s, me: alice).line(italian ? it : en, s, me: alice);
    }

    expect(line(null), 'Free');
    expect(line(lock()), 'bob is playing');
    expect(line(lock(who: alice)), 'You are playing');
    expect(line(lock(upload: true)), 'bob is uploading');
    expect(line(lock(upload: true), italian: true), 'bob sta caricando');
    expect(line(lock(stale: true)), 'Not responding');
  });

  test('facts: the version of the loader only when asked, never for Vanilla', () {
    expect(worldFacts(en, server()), ['Minecraft 1.21.1', 'Fabric', '42 mods']);
    expect(worldFacts(en, server(), loaderVersion: true)[1], 'Fabric 0.16.9');
    const vanilla = WorldChip(
      mcVersion: '1.21.4',
      loader: Loader.vanilla,
      loaderVersion: '1.21.4',
      mods: 0,
    );
    expect(worldFacts(en, server(), loaderVersion: true, world: vanilla), [
      'Minecraft 1.21.4',
      'Vanilla',
    ]);
    expect(worldFacts(en, server(profile: Profile.generic)), ['Generic folder']);
  });

  test('addresses: the name first, then the IP the hub sees, then this PC', () {
    expect(joinAddresses(server(held: lock())), (
      fixed: 'zerotier.survival.internal',
      direct: '192.0.2.10:25565',
    ));
    expect(joinAddresses(server(held: lock(), dns: '')).main, '192.0.2.10:25565');
    expect(
      joinAddresses(
        server(held: lock(ip: null), dns: null),
        localIps: ['192.0.2.7'],
        port: 25570,
      ).main,
      '192.0.2.7:25570',
    );
    expect(joinAddresses(server(held: lock(ip: null), dns: null)).main, isNull);
  });

  test('every type of event is in one filter, and in all', () {
    for (final type in EventType.all) {
      final e = [event(type)];
      expect(
        ActivityFilter.values.where((f) => f != ActivityFilter.all && f.of(e).isNotEmpty),
        hasLength(1),
        reason: type,
      );
      expect(ActivityFilter.all.of(e), e);
    }
    // one unknown to this version is not lost
    expect(ActivityFilter.all.of([event('future.type')]), hasLength(1));
  });

  test('the end of an upload is said by its save', () {
    final list = [
      event(EventType.unlock, data: const {'action': 'push'}),
      event(EventType.unlock, seq: 2, data: const {'action': 'play'}),
    ];
    expect(ActivityFilter.all.of(list).map((e) => e.seq), [2]);
    expect(ActivityFilter.sessions.of(list).map((e) => e.seq), [2]);
  });

  test('automatic saves are saves', () {
    expect(VersionFilter.saves.matches(version()), isTrue);
    expect(VersionFilter.saves.matches(version(kind: GenerationKind.restore)), isFalse);
    expect(VersionFilter.restores.matches(version(kind: GenerationKind.restore)), isTrue);
    expect(VersionFilter.problems.matches(version()), isFalse);
    expect(
      VersionFilter.problems.matches(
        version(damaged: const [DamagedFile(path: 'a', bad: 1, total: 1)]),
      ),
      isTrue,
    );
  });

  test('one threshold for a disk nearly full', () {
    DiskLevel of(int free, {int total = 2000, int min = 20}) =>
        DiskLevel.of(DiskInfo(free: free, total: total, minFree: min));
    expect(of(1200), DiskLevel.fine);
    expect(of(100), DiskLevel.fine);
    expect(of(99), DiskLevel.low); // 5 % of a large disk
    expect(of(39, total: 100), DiskLevel.low); // twice what is kept free
    expect(of(40, total: 100), DiskLevel.fine);
    expect(of(20), DiskLevel.low);
    expect(of(19), DiskLevel.full);
    // a hub that does not know its disk
    expect(of(0, total: 0), DiskLevel.fine);
    expect(DiskLevel.low.tone, MsTone.stale);
  });

  test('names of the mods', () {
    expect(modTitle('our-tweaks.jar'), 'our-tweaks');
    expect(modTitle('Create'), 'Create');
  });
}
