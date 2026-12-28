// The pieces as the page of the design shows them, in the dark and light Prato
// at 100 %.
@TestOn('linux')
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart';

import 'support/support.dart';

const _looks = {'dark': MsThemeData(), 'light': MsThemeData(brightness: Brightness.light)};

void _nothing() {}

const _long = 'The very long name of a server that everybody in the group likes';

final _servers = [
  server(held: lock()),
  server(
    id: 'mine',
    name: 'Skyblock',
    held: lock(who: alice),
    dns: null,
  ),
  server(
    id: 'creative',
    name: 'Creative',
    last: SessionRecord(memberId: 'c', name: 'carol', start: 0, end: ago(hours: 19, minutes: 52)),
  ),
  server(id: 'adventure', name: 'Adventure', held: lock(stale: true)),
  server(id: 'vanilla', name: 'Vanilla', held: lock(upload: true), empty: true),
];

Widget _slabs() => MsStack(
  gap: 8,
  children: [
    for (final s in _servers)
      ServerSlab(
        space: s,
        me: alice,
        onPressed: _nothing,
        actions: [
          switch (LockView.of(s, me: alice)) {
            LockView.free => const MsKey(label: 'Play', onPressed: _nothing),
            LockView.playing => const MsButton(
              label: 'Copy address',
              icon: MsIcons.copy,
              onPressed: _nothing,
            ),
            _ => const MsButton(label: 'What to do', icon: MsIcons.info, onPressed: _nothing),
          },
        ],
        below: s.id == 'creative'
            ? const MsProgress(value: .63, label: 'Downloading updates', valueLabel: '63%')
            : null,
      ),
  ],
);

Widget _heroes() => MsStack(
  children: [
    for (final s in [_servers[0], _servers[2], _servers[3], _servers[4]])
      ServerHero(
        space: s,
        me: alice,
        text: s.lock == null
            ? 'Open the app and press Play: it downloads the latest version and your PC becomes the host.'
            : null,
        actions: const [
          MsButton(label: 'Download zip', icon: MsIcons.download, onPressed: _nothing),
          MsButton(
            label: 'Release the lock…',
            icon: MsIcons.unlock,
            variant: MsButtonVariant.primary,
            onPressed: _nothing,
          ),
        ],
      ),
    WorldWhere(space: _servers[3], canForce: true),
  ],
);

final _events = [
  event(
    EventType.push,
    data: const {
      'kind': 'autosave',
      'stats': {'size': 38 << 20},
    },
  ),
  event(EventType.force, seq: 2, actor: 'alice', data: const {'from': 'carol'}, minutes: 1),
  event(EventType.lock, seq: 3, data: const {'action': 'play'}, minutes: 32),
  event(EventType.unlock, seq: 4, data: const {'durationMs': 2880000}, minutes: 67),
  event(EventType.restore, seq: 5, data: const {'restoredFrom': 37}, minutes: 110),
  event(
    EventType.gc,
    seq: 6,
    space: null,
    actor: null,
    data: const {'generations': 6, 'bytes': 1610612736},
    minutes: 152,
  ),
  event(EventType.stale, seq: 7, data: const {'holder': 'carol'}, minutes: 200),
];

Widget _activity() => ActivityPanel(
  events: _events,
  serverName: (_) => 'Survival',
  filter: ActivityFilter.all,
  onFilter: (_) {},
  onOlder: _nothing,
);

Widget _join() => MsStack(
  gap: 24,
  children: [
    MsList(
      children: [
        const CopyBox(
          label: 'Address',
          value: 'zerotier.survival.internal',
          note: 'The same for everyone, even when the host changes',
          copyLabel: 'Copy address',
          strong: true,
          onCopy: _nothing,
        ),
        const CopyBox(
          label: 'Direct IP',
          value: '192.0.2.10:25565',
          note: 'If the address does not work',
          copyLabel: 'Copy direct IP',
          onCopy: _nothing,
        ),
        for (final s in PortState.values)
          PortCheckRow(
            check: PortCheck(state: s, port: 25565, checkedAt: ago(minutes: 1)),
            onRetry: _nothing,
          ),
      ],
    ),
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const MsSectionHead('Online', trailing: OnlineCount(2, max: 10)),
        MsList(
          children: [
            OnlineRow('bob', isHost: true, since: now.subtract(const Duration(minutes: 34))),
            OnlineRow('carol', isMe: true, since: now.subtract(const Duration(minutes: 64))),
          ],
        ),
      ],
    ),
  ],
);

Widget _versions() => MsList(
  children: [
    VersionRow(version(), current: true, selected: false, onPressed: _nothing),
    VersionRow(version(n: 127, message: 'new castle'), selected: true, onPressed: _nothing),
    VersionRow(
      version(n: 126, kind: GenerationKind.restore, from: 51, author: 'alice', ts: ago(days: 1)),
      onPressed: _nothing,
    ),
    VersionRow(
      version(
        n: 53,
        damaged: const [DamagedFile(path: 'world/region/r.2.3.mca', bad: 14, total: 1024)],
      ),
      onPressed: _nothing,
    ),
  ],
);

Widget _other() => MsStack(
  gap: 24,
  children: [
    const OfflineNotice(inApp: true, retryIn: 12, onRetry: _nothing),
    const OfflineNotice(inApp: false, retryIn: 12, onRetry: _nothing),
    const MsWrap(
      gap: 24,
      children: [
        HubConnection(link: HubLink.online, hub: 'Homelab', latencyMs: 42),
        HubConnection(link: HubLink.connecting),
        HubConnection(link: HubLink.offline),
      ],
    ),
    const MsList(
      children: [
        ModRow(name: 'Chunky', version: '1.0.2', side: 'server', trailing: MsText('0.4 MB')),
        ModRow(name: 'our-tweaks.jar', side: 'client', notes: ['new'], enabled: false),
        ModRow(name: 'Fabric API', version: '3.2.2', side: 'both', notes: ['required by 7 mods']),
      ],
    ),
    MsList(
      children: [
        CleanupForm(
          space: _servers[0],
          controller: TextEditingController(text: '20'),
          preview: _preview,
          onKeep: (_) {},
          onClean: _nothing,
        ),
        CleanupForm(
          controller: TextEditingController(text: '20'),
          preview: _preview,
          onKeep: (_) {},
          onClean: _nothing,
        ),
        CleanupForm(
          controller: TextEditingController(text: '0'),
          preview: null,
          onKeep: (_) {},
          onClean: _nothing,
        ),
      ],
    ),
  ],
);

const _preview = GcPreview(
  keep: 20,
  now: 41,
  after: 34,
  bytes: 1932735283,
  spaces: [
    GcPreviewRow(id: 'survival', name: 'Survival', now: 27, after: 20, bytes: 1932735283),
    GcPreviewRow(id: 'creative', name: 'Creative', now: 14, after: 14, bytes: 0, ownRules: true),
  ],
);

void main() {
  setUpAll(loadMsFonts);

  final sheets = <String, (Widget Function(), Size, double?)>{
    'slabs': (_slabs, const Size(1440, 880), 712),
    'slabs_phone': (_slabs, const Size(390, 1500), null),
    'heroes': (_heroes, const Size(1440, 1680), 1096),
    'heroes_phone': (_heroes, const Size(390, 2300), null),
    'activity': (_activity, const Size(1440, 560), 360),
    'join': (_join, const Size(1440, 800), 540),
    'join_phone': (_join, const Size(390, 900), null),
    'versions': (_versions, const Size(1440, 420), 538),
    'versions_phone': (_versions, const Size(390, 520), null),
    'other': (_other, const Size(1440, 1000), 832),
    'other_phone': (_other, const Size(390, 1800), null),
    'long_name': (
      () => MsStack(
        children: [
          ServerSlab(
            space: server(name: _long, held: lock()),
            actions: const [
              MsButton(label: 'Copy address', icon: MsIcons.copy, onPressed: _nothing),
            ],
          ),
          ServerHero(
            space: server(name: _long, held: lock(stale: true)),
          ),
        ],
      ),
      const Size(1000, 800),
      680,
    ),
  };
  for (final MapEntry(key: name, value: (build, size, width)) in sheets.entries) {
    for (final MapEntry(key: look, value: theme) in _looks.entries) {
      testWidgets('$name $look', (t) async {
        await show(t, build(), size: size, width: width, theme: theme);
        await expectLater(find.byType(WidgetsApp), matchesGoldenFile('goldens/${name}_$look.png'));
      });
    }
  }

  testWidgets('Italian, where the texts are longer', (t) async {
    await show(t, _slabs(), size: const Size(390, 1600), strings: it);
    await expectLater(find.byType(WidgetsApp), matchesGoldenFile('goldens/slabs_phone_it.png'));
    await show(t, _other(), size: const Size(1440, 1000), width: 832, strings: it);
    await expectLater(find.byType(WidgetsApp), matchesGoldenFile('goldens/other_it.png'));
  });

  for (final MapEntry(key: look, value: theme) in _looks.entries) {
    testWidgets('dialogs $look', (t) async {
      Future<void> at(String name, Future<Object?> Function(BuildContext) open) async {
        await showAsk(t, open, size: const Size(1000, 640), theme: theme);
        await expectLater(
          find.byType(WidgetsApp),
          matchesGoldenFile('goldens/dialog_${name}_$look.png'),
        );
      }

      await at('force', (c) => confirmForcePlay(c, server(held: lock())));
      await t.tap(find.text('Continue…'));
      await t.pumpAndSettle();
      await expectLater(
        find.byType(WidgetsApp),
        matchesGoldenFile('goldens/dialog_force2_$look.png'),
      );
      await at('release', (c) => confirmRelease(c, server(held: lock(stale: true))));
      await at('cleanup', (c) => confirmCleanup(c, keep: 20, preview: _preview));
      await at(
        'restore',
        (c) => showMsDialog<bool>(
          context: c,
          builder: (_) => RestoreDialog(
            space: server(held: lock()),
            version: version(n: 41),
            onConfirm: _nothing,
            onCancel: _nothing,
          ),
        ),
      );
    });
  }
}
