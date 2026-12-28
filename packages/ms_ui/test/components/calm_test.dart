// Everything on one page: nothing overflows with text at 200 %, nothing moves
// with reduced motion and nothing asks for frames at rest.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ms_ui/ms_ui.dart';

import '../support/golden.dart';

void _none(Object? _) {}
void _press() {}

/// Each kind of component once. [on] is the other value of all that springs.
class _All extends StatelessWidget {
  const _All({this.on = false, this.running = false});

  final bool on;

  /// With what moves for as long as it is shown.
  final bool running;

  @override
  Widget build(BuildContext context) {
    final c = MsTheme.colorsOf(context);
    return SingleChildScrollView(
      child: MsStack(
        children: [
          const MsPageHead(
            title: 'History',
            text: 'Survival, Minecraft 1.21.1',
            back: MsBackButton(label: 'Servers', onPressed: _press),
            actions: [MsButton(label: 'Clean up now', onPressed: _press)],
          ),
          const MsAlert(
            title: 'Hub not reachable',
            text: 'Retrying in 12 s.',
            tone: MsTone.stale,
            icon: MsIcons.warn,
            actions: [MsButton(label: 'Try again', icon: MsIcons.refresh, onPressed: _press)],
          ),
          MsWrap(
            children: [
              const MsKey(label: 'Play', onPressed: _press),
              const MsButton(label: 'Connect', variant: MsButtonVariant.primary, onPressed: _press),
              MsButton(label: 'Change', icon: MsIcons.folder, loading: running, onPressed: _press),
              const MsButton.icon(icon: MsIcons.copy, label: 'Copy', onPressed: _press),
              MsSwitch(value: on, semanticLabel: 'Bot', onChanged: _none),
              MsStateMark(
                icon: MsIcons.play,
                label: on ? 'Playing' : 'Free',
                tone: on ? MsTone.play : MsTone.free,
              ),
              const MsChip('players only'),
              const MsAvatars(['alice', 'bob']),
              const MsTile(id: 'survival'),
            ],
          ),
          MsSegmented<bool>(
            semanticLabel: 'Kind',
            value: on,
            onChanged: _none,
            segments: const [
              MsSegment(value: true, label: 'Saves'),
              MsSegment(value: false, label: 'Restores'),
            ],
          ),
          MsTabs<bool>(
            semanticLabel: 'Sections',
            value: on,
            onChanged: _none,
            tabs: const [
              MsTab(value: true, label: 'Overview'),
              MsTab(value: false, label: 'History', count: '128'),
            ],
          ),
          MsSlab(
            colors: MsSlabColors.of(c, on ? MsTone.play : MsTone.neutral),
            semanticLabel: 'Survival',
            onPressed: _press,
            child: const MsText('Survival', role: MsTextRole.titleL),
          ),
          MsList(
            children: [
              MsListRow(title: 'Create', meta: const ['6.0.6'], selected: on, onPressed: _press),
              const MsSettingRow(
                title: 'Default memory',
                description: 'The memory a new server starts with.',
                control: MsButton(label: 'Change', onPressed: _press),
              ),
              MsCheckbox(value: on, label: 'Alerts', onChanged: _none),
            ],
          ),
          MsSteps(
            semanticLabel: 'Steps',
            positionLabel: (at, of) => 'Step $at of $of',
            current: on ? 1 : 0,
            steps: const [MsStep('Update'), MsStep('Playing'), MsStep('Stop')],
          ),
          MsProgress(value: on ? .8 : .2, label: 'Downloading updates', flat: !running),
          const MsFacts([MsFact('Duration', '1 h 12 min'), MsFact('Last save', '#129')]),
          const MsStats(
            children: [MsStat(value: '3', label: 'Servers')],
          ),
          if (running) const MsSkeleton(),
          const MsEmptyState(icon: MsIcons.save, title: 'No servers yet', text: 'Admins add them.'),
        ],
      ),
    );
  }
}

Widget _still(Widget child) => Builder(
  builder: (context) =>
      MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child),
);

void main() {
  setUpAll(loadMsFonts);

  for (final width in [320.0, 1100.0]) {
    testWidgets('text at 200 % fits in $width', (t) async {
      await show(
        t,
        SizedBox(width: width, height: 800, child: const _All()),
        size: Size(width + 16, 820),
        textScale: 2,
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('no frames at rest', (t) async {
    await show(t, const SizedBox(width: 1000, height: 800, child: _All()));
    await t.pumpAndSettle();
    expect(t.binding.hasScheduledFrame, isFalse);
    await t.pump(const Duration(seconds: 5));
    expect(t.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('what runs draws a frame a step, not every frame', (t) async {
    await show(t, const SizedBox(width: 1000, height: 2400, child: _All(running: true)));
    await t.pump(const Duration(seconds: 1));
    expect(t.hasRunningAnimations, isFalse, reason: 'steps come from timers, not tickers');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('reduced motion: a change is there in one frame, nothing runs', (t) async {
    for (final running in [false, true]) {
      Widget page({required bool on}) => SizedBox(
        width: 1000,
        height: 2400,
        child: _still(_All(on: on, running: running)),
      );
      await show(t, page(on: false), size: const Size(1100, 2500));
      await t.pump();
      await show(t, page(on: true), size: const Size(1100, 2500));
      await t.pump();
      expect(t.hasRunningAnimations, isFalse);
      expect(t.binding.hasScheduledFrame, isFalse);
      final now = await pixels(t);
      await t.pump(const Duration(seconds: 3));
      final later = await pixels(t);
      expect(_same(now, later), isTrue, reason: 'something still moves');
    }
  });

  testWidgets('with motion a change springs, then stops', (t) async {
    await show(t, const SizedBox(width: 1000, height: 2400, child: _All()));
    await t.pumpAndSettle();
    await show(t, const SizedBox(width: 1000, height: 2400, child: _All(on: true)));
    await t.pump();
    expect(t.hasRunningAnimations, isTrue);
    await t.pumpAndSettle();
    expect(t.binding.hasScheduledFrame, isFalse);
  });
}

bool _same(Pixels a, Pixels b) {
  if (a.width != b.width || a.height != b.height) return false;
  for (var y = 0; y < a.height; y++) {
    for (var x = 0; x < a.width; x++) {
      if (a.at(x, y) != b.at(x, y)) return false;
    }
  }
  return true;
}
