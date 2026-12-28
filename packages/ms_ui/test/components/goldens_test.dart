// Every component in its states, in the four looks at 100 %. The states and
// the texts are those of the page of the design.
@TestOn('linux')
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_ui/ms_ui.dart';

import '../support/golden.dart';

const _states = [
  ('rest', MsStates()),
  ('hover', MsStates.hover),
  ('pressed', MsStates.press),
  ('focus', MsStates.focus),
];

void _nothing() {}

/// Specimens side by side with their names below, as in the design.
Widget _sheet(List<(String, Widget)> items, {double? width}) => Builder(
  builder: (context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 1000),
    child: Wrap(
      spacing: 24,
      runSpacing: 24,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        for (final (name, child) in items)
          SizedBox(
            width: width,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                child,
                MsText(name, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
              ],
            ),
          ),
      ],
    ),
  ),
);

Widget _button(
  String label, {
  MsIconData? icon,
  MsButtonVariant variant = MsButtonVariant.tonal,
  MsButtonSize? size,
  bool loading = true,
}) => _sheet([
  for (final (name, s) in _states)
    (
      name,
      MsButton(
        label: label,
        icon: icon,
        variant: variant,
        size: size,
        forcedStates: s,
        onPressed: _nothing,
      ),
    ),
  ('disabled', MsButton(label: label, icon: icon, variant: variant, size: size, onPressed: null)),
  if (loading)
    (
      'loading',
      MsButton(
        label: label,
        icon: icon,
        variant: variant,
        size: size,
        loading: true,
        onPressed: _nothing,
      ),
    ),
]);

Widget _key({bool large = false}) => _sheet([
  for (final (name, s) in _states)
    (name, MsKey(label: 'Play', large: large, forcedStates: s, onPressed: _nothing)),
  ('disabled', MsKey(label: 'Play', large: large, onPressed: null)),
  if (!large) ('warm', const MsKey(label: 'Force and play', warm: true, onPressed: _nothing)),
]);

const _filter = [
  MsSegment(value: 0, label: 'All'),
  MsSegment(value: 1, label: 'Saves'),
  MsSegment(value: 2, label: 'Restores'),
];

Widget _segmented(Map<int, MsStates> forced, {bool enabled = true}) => MsSegmented<int>(
  semanticLabel: 'Show',
  segments: _filter,
  value: 0,
  forcedStates: forced,
  onChanged: enabled ? (_) {} : null,
);

Widget _tabs(Map<int, MsStates> forced) => MsTabs<int>(
  semanticLabel: 'Sections',
  tabs: const [
    MsTab(value: 0, label: 'Overview'),
    MsTab(value: 1, label: 'Mods', count: '42'),
    MsTab(value: 2, label: 'History', count: '128'),
  ],
  value: 0,
  forcedStates: forced,
  onChanged: (_) {},
);

Widget _nav({MsStates? s, bool current = false, Widget? tile, String? subtitle}) => SizedBox(
  width: 232,
  child: MsNavItem(
    label: tile == null ? 'Home' : 'Survival',
    icon: tile == null ? MsIcons.home : null,
    leading: tile,
    subtitle: subtitle,
    trailing: tile == null ? null : const MsIcon(MsIcons.play),
    current: current,
    forcedStates: s,
    onPressed: _nothing,
  ),
);

Widget _row(int chosen, [MsStates? s]) => MsList(
  children: [
    for (final (i, n) in ['Create', 'Jade'].indexed)
      MsListRow(
        title: n,
        selected: i == chosen,
        forcedStates: i == 0 ? s ?? const MsStates() : const MsStates(),
        onPressed: _nothing,
      ),
  ],
);

MsSlabColors _tone(BuildContext context, MsTone tone, {bool quiet = false}) => quiet
    ? MsSlabColors.quiet(MsTheme.colorsOf(context), tone)
    : MsSlabColors.of(MsTheme.colorsOf(context), tone);

Widget _slab(String id, MsTone tone, String state, MsIconData icon, {MsStates? s}) => SizedBox(
  width: 720,
  child: Builder(
    builder: (context) => MsSlab(
      colors: _tone(context, tone, quiet: tone != MsTone.play),
      semanticLabel: id,
      forcedStates: s ?? const MsStates(),
      onPressed: _nothing,
      child: Row(
        spacing: 20,
        children: [
          MsTile(id: id),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MsText(id, role: MsTextRole.titleL),
                const MsText('Minecraft 1.21.1, Fabric, 42 mods'),
                const SizedBox(height: 12),
                MsWrap(
                  gap: 12,
                  children: [
                    MsStateMark(icon: icon, label: state, tone: tone),
                    const MsText('alice played 2 h ago'),
                  ],
                ),
              ],
            ),
          ),
          if (tone == MsTone.free)
            const MsKey(label: 'Play', onPressed: _nothing)
          else
            const MsButton(
              label: 'Copy address',
              icon: MsIcons.copy,
              size: MsButtonSize.large,
              onPressed: _nothing,
            ),
        ],
      ),
    ),
  ),
);

Widget _choice({bool on = false, bool radio = false, MsStates? s, bool enabled = true}) => SizedBox(
  width: 420,
  child: radio
      ? MsRadioGroup<int>(
          semanticLabel: 'Loader',
          value: on ? 0 : null,
          forcedStates: {0: s ?? const MsStates()},
          onChanged: enabled ? (_) {} : null,
          options: [
            MsRadioOption(
              value: 0,
              label: enabled ? 'Fabric' : 'Paper',
              description: enabled ? null : 'Does not exist for this version.',
            ),
          ],
        )
      : MsCheckbox(label: 'Alerts', value: on, forcedStates: s, onChanged: (_) {}),
);

final _sheets = <String, Widget Function()>{
  'button_tonal': () => _button('Change', icon: MsIcons.folder),
  'button_primary': () => _button('Connect', variant: MsButtonVariant.primary),
  'button_danger': () => _button('Force and play', variant: MsButtonVariant.danger, loading: false),
  'button_text': () => _button('Cancel', variant: MsButtonVariant.text, loading: false),
  'button_small': () => _button('Update all', size: MsButtonSize.small, loading: false),
  'button_icon': () => _sheet([
    for (final (name, s) in _states)
      (
        name,
        MsButton.icon(
          icon: MsIcons.copy,
          label: 'Copy address',
          forcedStates: s,
          onPressed: _nothing,
        ),
      ),
    ('disabled', const MsButton.icon(icon: MsIcons.copy, label: 'Copy address', onPressed: null)),
  ]),
  'key': _key,
  'key_large': () => _key(large: true),
  'segmented': () => _sheet([
    ('rest', _segmented({})),
    ('hover', _segmented({1: MsStates.hover})),
    ('pressed', _segmented({1: MsStates.press})),
    ('focus', _segmented({1: MsStates.focus})),
    ('chosen, focus', _segmented({0: MsStates.focus})),
    ('disabled', _segmented({}, enabled: false)),
  ]),
  'tabs': () => _sheet([
    ('rest', _tabs({})),
    ('hover', _tabs({1: MsStates.hover})),
    ('focus', _tabs({1: MsStates.focus})),
  ]),
  'nav_item': () => _sheet([
    ('rest', _nav()),
    ('hover', _nav(s: MsStates.hover)),
    ('focus', _nav(s: MsStates.focus)),
    ('chosen', _nav(current: true)),
    ('chosen, focus', _nav(current: true, s: MsStates.focus)),
    (
      'with a tile',
      _nav(
        tile: const MsTile(id: 'survival', cell: 4),
        subtitle: 'carol is playing',
      ),
    ),
  ]),
  'nav_bar': () => const SizedBox(
    width: 375,
    child: MsNavBar(
      semanticLabel: 'Main',
      children: [
        MsNavItem(label: 'Servers', icon: MsIcons.server, current: true, onPressed: _nothing),
        MsNavItem(label: 'Download', icon: MsIcons.download, onPressed: _nothing),
        MsNavItem(label: 'Admin', icon: MsIcons.shield, onPressed: _nothing),
      ],
    ),
  ),
  'switch': () => _sheet([
    for (final on in [false, true]) ...[
      for (final (name, s) in _states)
        if (!s.pressed)
          (
            '${on ? 'on' : 'off'}, $name',
            MsSwitch(value: on, semanticLabel: 'Example', forcedStates: s, onChanged: (_) {}),
          ),
      ('disabled', MsSwitch(value: on, semanticLabel: 'Example', onChanged: null)),
    ],
  ]),
  'choice': () => _sheet([
    ('off', _choice()),
    ('hover', _choice(s: MsStates.hover)),
    ('focus', _choice(s: MsStates.focus)),
    ('on', _choice(on: true)),
    ('radio off', _choice(radio: true)),
    ('radio on', _choice(radio: true, on: true)),
    ('disabled', _choice(radio: true, enabled: false)),
  ]),
  'slider': () => _sheet([
    ('rest', MsSlider(value: .4, semanticLabel: 'Memory', onChanged: (_) {})),
    (
      'focus',
      MsSlider(value: .4, semanticLabel: 'Memory', forcedStates: MsStates.focus, onChanged: (_) {}),
    ),
    ('disabled', const MsSlider(value: .4, semanticLabel: 'Memory', onChanged: null)),
  ], width: 240),
  'text_input': () => _sheet([
    for (final (name, s) in _states)
      if (!s.pressed)
        (
          name,
          MsTextInput(
            controller: TextEditingController(text: 'Homelab'),
            semanticLabel: 'Hub name',
            forcedStates: s,
          ),
        ),
    ('empty', const MsTextInput(placeholder: 'Hub name', icon: MsIcons.search)),
    ('error', const MsTextInput(label: 'Hub name', error: 'Enter a name', placeholder: 'Hub name')),
    (
      'disabled',
      MsTextInput(
        controller: TextEditingController(text: 'Homelab'),
        semanticLabel: 'Hub name',
        enabled: false,
      ),
    ),
    (
      'number',
      MsTextInput(
        controller: TextEditingController(text: '15'),
        semanticLabel: 'Minutes',
        unit: 'minutes',
        width: 88,
      ),
    ),
  ], width: 264),
  'select': () => _sheet([
    for (final (name, s) in _states)
      if (!s.pressed)
        (
          name,
          MsSelect<int>(
            semanticLabel: 'Sort',
            value: 0,
            forcedStates: s,
            options: const [MsSelectOption(value: 0, label: 'Relevance')],
            onChanged: (_) {},
          ),
        ),
    (
      'disabled, with a label and help',
      const MsSelect<int>(
        label: 'Sort',
        help: 'Only for the results of Modrinth.',
        value: null,
        placeholder: 'Choose',
        options: [],
        onChanged: null,
      ),
    ),
  ], width: 264),
  'state_mark': () => _sheet([
    ('free', const MsStateMark(icon: MsIcons.free, label: 'Free', tone: MsTone.free)),
    ('playing', const MsStateMark(icon: MsIcons.play, label: 'Playing', tone: MsTone.play)),
    ('stale', const MsStateMark(icon: MsIcons.wait, label: 'Not responding', tone: MsTone.stale)),
    ('error', const MsStateMark(icon: MsIcons.warn, label: 'Damaged', tone: MsTone.error)),
    ('neutral', const MsStateMark(icon: MsIcons.info, label: 'Off', tone: MsTone.neutral)),
  ]),
  'chip': () => _sheet([
    ('plain', const MsChip('players only')),
    ('good', const MsChip('Current', tone: MsChipTone.good)),
    ('warning', const MsChip('1 damaged file', tone: MsChipTone.warning)),
    ('pattern, fixed', const MsChip.pattern('logs/**')),
    (
      'pattern, own',
      const MsChip.pattern('bluemap/**', removeLabel: 'Remove bluemap/**', onRemove: _nothing),
    ),
  ]),
  'slab': () => _sheet([
    ('free', _slab('survival', MsTone.free, 'Free', MsIcons.free)),
    ('playing', _slab('creative', MsTone.play, 'Playing', MsIcons.play)),
    ('stale', _slab('adventure', MsTone.stale, 'Not responding', MsIcons.wait)),
    ('pressed', _slab('sky', MsTone.free, 'Free', MsIcons.free, s: MsStates.press)),
    ('focus', _slab('sky', MsTone.free, 'Free', MsIcons.free, s: MsStates.focus)),
  ]),
  'hero': () => _sheet([
    for (final (id, tone, lit) in [
      ('creative', MsTone.play, true),
      ('survival', MsTone.free, false),
    ])
      (
        id,
        SizedBox(
          width: 960,
          child: Builder(
            builder: (context) {
              final colors = _tone(context, tone, quiet: tone != MsTone.play);
              return MsHero(
                colors: colors,
                landscape: MsLandscape(id: id, colors: colors, lit: lit),
                top: Row(
                  spacing: 24,
                  children: [
                    MsTile(id: id),
                    Expanded(child: MsText(id, role: MsTextRole.display)),
                  ],
                ),
                bottom: const MsSplitRow(
                  start: MsText('alice for 1 h 12 min, 3 online', role: MsTextRole.titleL),
                  end: MsKey(label: 'Play', large: true, onPressed: _nothing),
                ),
              );
            },
          ),
        ),
      ),
  ]),
  'list_row': () => _sheet([
    (
      'rest',
      const MsList(
        children: [
          MsListRow(
            title: 'Create',
            meta: ['6.0.6'],
            trailing: MsButton(label: 'Update', onPressed: _nothing),
          ),
          MsListRow(
            title: 'Jade',
            meta: ['15.10.0', 'Players only'],
            trailing: MsButton(label: 'Update', onPressed: _nothing),
          ),
        ],
      ),
    ),
    ('a choice, hover', _row(-1, MsStates.hover)),
    ('a choice, chosen', _row(0)),
    ('a choice, focus', _row(-1, MsStates.focus)),
    (
      'facts',
      const MsList(
        dense: true,
        children: [
          MsListRow(title: '192.0.2.10:25565', mono: true, trailing: MsChip('direct')),
          MsListRow(title: 'Off', enabled: false, meta: ['disabled']),
        ],
      ),
    ),
  ], width: 420),
  'setting_row': () => SizedBox(
    width: 720,
    child: MsList(
      children: [
        MsSettingRow(
          title: 'Stop when empty',
          description: 'After 30 min with no players, after saving.',
          control: MsSwitch(value: true, semanticLabel: 'Stop when empty', onChanged: (_) {}),
        ),
        MsSettingRow(
          title: 'Default memory',
          description: 'The memory a new server starts with.',
          control: MsTextInput(
            controller: TextEditingController(text: '6'),
            semanticLabel: 'Memory',
            unit: 'GB',
            width: 88,
          ),
        ),
        const MsSettingRow(
          title: 'Folder',
          icon: MsIcons.folder,
          value: '/srv/minesync',
          source: 'MINESYNC_DATA',
          below: MsText('Default: /var/lib/minesync', tone: MsTextTone.secondary),
        ),
      ],
    ),
  ),
  'alert': () => const SizedBox(
    width: 720,
    child: MsStack(
      children: [
        MsAlert(
          tone: MsTone.stale,
          title: 'Hub not reachable',
          text: 'Retrying in 12 s.',
          actions: [
            MsButton(
              label: 'Try again',
              icon: MsIcons.refresh,
              variant: MsButtonVariant.primary,
              size: MsButtonSize.medium,
              onPressed: _nothing,
            ),
          ],
        ),
        MsAlert(
          tone: MsTone.error,
          icon: MsIcons.lock,
          title: 'Control of Survival lost: server stopped',
          text: 'Another PC forced the server.',
        ),
        MsAlert(
          tone: MsTone.play,
          icon: MsIcons.refresh,
          title: 'MineSync 0.2.1 is ready',
          text: 'Restarting takes a few seconds.',
          actions: [
            MsButton(label: 'Later', onPressed: _nothing),
            MsButton(
              label: 'Restart',
              variant: MsButtonVariant.primary,
              size: MsButtonSize.medium,
              onPressed: _nothing,
            ),
          ],
        ),
        MsAlert(tone: MsTone.free, title: 'Ready to play', text: 'The pack is up to date.'),
        MsAlert(title: 'Bot turned off', text: 'No messages are sent.'),
      ],
    ),
  ),
  'progress': () => _sheet([
    ('running', const MsProgress(value: .63, semanticLabel: 'Download')),
    ('quantity', const MsProgress(value: .4, semanticLabel: 'Disk', flat: true)),
    (
      'nearly full',
      const MsProgress(value: .98, semanticLabel: 'Disk', flat: true, tone: MsTone.stale),
    ),
    (
      'with a label',
      const MsProgress(
        value: .28,
        label: 'Downloading updates',
        valueLabel: '28%',
        detail: '12 of 43 MB, 1 min left',
      ),
    ),
  ], width: 420),
  'steps': () => SizedBox(
    width: 720,
    child: Builder(
      builder: (context) => MsStack(
        children: [
          MsSteps(
            semanticLabel: 'Session',
            colors: _tone(context, MsTone.play),
            current: 2,
            steps: const [MsStep('Update'), MsStep('Start'), MsStep('Playing'), MsStep('Stop')],
          ),
          const MsSteps(
            semanticLabel: 'New server',
            current: 1,
            steps: [
              MsStep('Origin'),
              MsStep('Version'),
              MsStep('Mods', skipped: true),
              MsStep('EULA'),
            ],
          ),
        ],
      ),
    ),
  ),
  'console': () => SizedBox(
    width: 720,
    height: 300,
    child: MsConsole(
      semanticLabel: 'Console',
      liveLabel: (n) => '$n new lines',
      lines: const [
        MsConsoleLine('Starting minecraft server version 1.21.1', time: '20:14:02', level: 'INFO'),
        MsConsoleLine('Preparing spawn area: 84%', time: '20:14:05', kind: MsLineKind.dim),
        MsConsoleLine(
          'Can\'t keep up! Is the server overloaded?',
          time: '20:14:09',
          level: 'WARN',
          kind: MsLineKind.warn,
        ),
        MsConsoleLine(
          'Failed to load a recipe',
          time: '20:14:10',
          level: 'ERROR',
          kind: MsLineKind.err,
        ),
        MsConsoleLine('alice joined the game', time: '20:15:00', kind: MsLineKind.join),
        MsConsoleLine('World saved', time: '20:15:30', kind: MsLineKind.ok),
        MsConsoleLine('> list', time: '20:16:00', kind: MsLineKind.cmd),
      ],
      input: const MsTextInput(placeholder: 'Command', mono: true, icon: MsIcons.terminal),
    ),
  ),
  'dialog': () => _sheet([
    (
      'one of two',
      const MsDialog(
        tone: MsDialogTone.danger,
        icon: MsIcons.unlock,
        step: 'Step 2 of 2',
        title: 'Force and play?',
        body: MsStack(
          gap: 20,
          children: [
            MsText('This cannot be undone.'),
            MsFacts([MsFact('May lose', 'at most the last ~5 unsaved minutes')]),
          ],
        ),
        actions: [
          MsButton(label: "Don't force", onPressed: _nothing),
          MsButton(label: 'Force and play', variant: MsButtonVariant.danger, onPressed: _nothing),
        ],
      ),
    ),
    (
      'with controls',
      MsDialog(
        title: 'Restore #128?',
        icon: MsIcons.history,
        leadingActions: const [MsButton(label: 'Remove…', onPressed: _nothing)],
        body: MsStack(
          children: [
            _segmented({}),
            const MsTextInput(label: 'Name', placeholder: 'Survival', counter: '0 / 40'),
            const MsList(
              children: [MsListRow(title: 'level.dat', trailing: MsChip('1 KB'))],
            ),
          ],
        ),
        actions: const [
          MsButton(label: 'Cancel', onPressed: _nothing),
          MsButton(label: 'Restore', variant: MsButtonVariant.primary, onPressed: _nothing),
        ],
      ),
    ),
  ]),
  'toast': () => _sheet([
    ('plain', const MsToast(MsToastData('Copied to the clipboard'))),
    (
      'with Undo',
      const MsToast(MsToastData('Pattern removed', actionLabel: 'Undo', onAction: _nothing)),
    ),
    (
      'error',
      const MsToast(
        MsToastData('Not saved', detail: 'The hub did not answer.', error: true),
        closeLabel: 'Close',
        onClose: _nothing,
      ),
    ),
  ]),
  'change_bar': () => const SizedBox(
    width: 720,
    child: MsChangeBar(
      count: 3,
      title: 'changes to apply',
      text: 'Lithium 0.15.0 to 0.15.1, and 2 more',
      actions: [
        MsButton(label: 'Discard', variant: MsButtonVariant.text, onPressed: _nothing),
        MsButton(
          label: 'Apply and upload…',
          icon: MsIcons.upload,
          variant: MsButtonVariant.primary,
          onPressed: _nothing,
        ),
      ],
    ),
  ),
  'figures': () => _sheet([
    (
      'stats',
      const MsStats(
        children: [
          MsStat(value: '3', label: 'Servers'),
          MsStat(value: '1', label: 'Open now'),
        ],
      ),
    ),
    (
      'facts',
      const SizedBox(
        width: 260,
        child: MsFacts([
          MsFact('Duration', '1 h 12 min'),
          MsFact('Last save', '#129'),
          MsFact('Folder', '/srv/minesync', mono: true),
        ]),
      ),
    ),
    (
      'table',
      const SizedBox(
        width: 420,
        child: MsTable(
          columns: [MsTableColumn('Server'), MsTableColumn('Now'), MsTableColumn('After')],
          rows: [
            [MsText('Survival'), MsText('128'), MsText('96')],
            [MsText('Creative'), MsText('57'), MsText('20')],
          ],
        ),
      ),
    ),
  ]),
  'pictures': () => _sheet([
    (
      'tiles',
      const Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          MsTile(id: 'survival', cell: 8),
          MsTile(id: 'creative', cell: 8),
          MsTile(id: 'adventure', cell: 8),
          MsTile(id: 'winter', cell: 8),
          MsTile(id: 'coast', cell: 8),
          MsTile(id: 'vanilla-2', cell: 8),
        ],
      ),
    ),
    (
      'faces',
      const Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          MsAvatar('alice', cell: 6),
          MsAvatar('bob', cell: 6),
          MsAvatar('carol', cell: 6),
        ],
      ),
    ),
    ('together', const MsAvatars(['alice', 'bob', 'carol'])),
    (
      'icons',
      SizedBox(
        width: 640,
        child: Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [for (final i in MsIcons.values) MsIcon(i, size: 32)],
        ),
      ),
    ),
    ('logo', const MsLogo(size: 64)),
  ]),
  'empty': () => _sheet([
    (
      'empty',
      const MsEmptyState(
        icon: MsIcons.server,
        title: 'No servers yet',
        text: 'Servers created by admins appear here.',
      ),
    ),
    (
      'loading',
      const MsStack(
        gap: 12,
        children: [MsSkeleton(part: .6, height: 28), MsSkeleton(), MsSkeleton(part: .8)],
      ),
    ),
  ], width: 420),
  'page': () => const SizedBox(
    width: 960,
    child: MsStack(
      gap: 24,
      children: [
        MsPageHead(
          title: 'History',
          text: 'Survival, Minecraft 1.21.1, Fabric 0.16.9',
          back: MsBackButton(label: 'Servers', onPressed: _nothing),
          actions: [MsButton(label: 'Clean up now', onPressed: _nothing)],
        ),
        MsPane(
          child: MsSectionHead('Online', trailing: MsText('3 / 10', tone: MsTextTone.secondary)),
        ),
      ],
    ),
  ),
  'bars': () => SizedBox(
    width: 960,
    child: MsStack(
      children: [
        for (final os in [MsTitlebarOs.linux, MsTitlebarOs.mac])
          MsTitlebar(
            os: os,
            title: 'MineSync',
            version: '0.2.0',
            crumbs: const ['Servers', 'Survival'],
            minimizeLabel: 'Minimise',
            maximizeLabel: 'Maximise',
            closeLabel: 'Close',
            maximized: os == MsTitlebarOs.mac,
            onMinimize: _nothing,
            onMaximize: _nothing,
            onClose: _nothing,
            forcedHover: os == MsTitlebarOs.linux ? 2 : 1,
            end: const [MsConnection(label: '42 ms', online: true)],
          ),
        MsHeader(
          name: 'Homelab',
          version: 'MineSync 0.2.0',
          nav: MsTabs<int>(
            semanticLabel: 'Main',
            value: 0,
            onChanged: (_) {},
            tabs: const [
              MsTab(value: 0, label: 'Servers', icon: MsIcons.server),
              MsTab(value: 1, label: 'Download', icon: MsIcons.download),
              MsTab(value: 2, label: 'Admin', icon: MsIcons.shield),
            ],
          ),
          end: const [
            MsConnection(label: 'Hub not reachable', online: false),
            MsButton.icon(icon: MsIcons.sun, label: 'Light theme', onPressed: _nothing),
          ],
        ),
      ],
    ),
  ),
};

void main() {
  setUpAll(loadMsFonts);

  // sizes for a mouse: under test the platform is Android
  const mouse = TargetPlatformVariant({TargetPlatform.linux});

  for (final MapEntry(key: name, value: sheet) in _sheets.entries) {
    testWidgets(name, (t) async {
      setView(t, size: const Size(1280, 2400));
      for (final MapEntry(key: look, value: theme) in looks.entries) {
        await t.pumpWidget(
          KeyedSubtree(
            key: ValueKey(look),
            child: host(
              sheet(),
              // still: the first step of what moves
              theme: theme.copyWith(reducedMotion: true),
              size: const Size(1280, 2400),
            ),
          ),
        );
        await t.pump();
        final image = await capture(t);
        await expectLater(image, matchesGoldenFile('goldens/$name/$look.png'));
        image.dispose();
      }
    }, variant: mouse);
  }

  // the menus and the tooltip are over the page: see their own test
  testWidgets('menu and tooltip', (t) async {
    setView(t, size: const Size(640, 320));
    for (final MapEntry(key: look, value: theme) in looks.entries) {
      await t.pumpWidget(
        KeyedSubtree(
          key: ValueKey(look),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(size: Size(1280, 320)),
              child: MsTheme(
                data: theme.copyWith(reducedMotion: true),
                child: RepaintBoundary(
                  child: ColoredBox(
                    color: theme.colors.surface,
                    child: Overlay.wrap(
                      child: const Padding(
                        padding: EdgeInsets.all(16),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            MsButton.icon(
                              icon: MsIcons.refresh,
                              label: 'Refresh the list',
                              onPressed: _nothing,
                            ),
                            MsMenu(
                              label: 'More',
                              items: [
                                MsMenuItem(
                                  label: 'Download from the hub',
                                  icon: MsIcons.download,
                                  onSelected: _nothing,
                                ),
                                MsMenuItem(
                                  label: 'Upload to the hub',
                                  icon: MsIcons.upload,
                                  onSelected: null,
                                ),
                                MsMenuItem(
                                  label: 'Delete…',
                                  icon: MsIcons.trash,
                                  danger: true,
                                  onSelected: _nothing,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.byType(MsMenu));
      await t.pumpAndSettle();
      final tip = t.widget<MsTooltip>(find.byType(MsTooltip).first);
      expect(tip.message, 'Refresh the list');
      await expectLater(find.byType(Overlay), matchesGoldenFile('goldens/menu/$look.png'));
    }
  }, variant: mouse);
}
