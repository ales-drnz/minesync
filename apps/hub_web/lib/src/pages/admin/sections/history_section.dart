// History and disk: hub disk with the space per server (`/usage`), retention
// rules with the live preview (`POST /gc/preview` with the draft rules), free
// space threshold (the higher of the two values applies), cleanup now.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show CleanupForm, DiskLevel, confirmCleanup;

import '../../../l10n/l10n.dart';
import '../../../state/hub_state.dart';
import '../../../state/retry_when_online.dart';
import '../../../widgets/feedback.dart';
import '../admin_data.dart';
import '../widgets/setting_inputs.dart';
import '../widgets/setting_row.dart';

class HistorySection extends StatefulWidget {
  const HistorySection({super.key, this.previewDelay = const Duration(milliseconds: 400)});

  /// Wait after the last edit before asking for a preview.
  final Duration previewDelay;

  @override
  State<HistorySection> createState() => _HistorySectionState();
}

class _HistorySectionState extends State<HistorySection> with RetryWhenOnline {
  final _keep = TextEditingController(text: '${CleanupKeep.preset}');
  Timer? _rulesTimer;
  Timer? _keepTimer;
  (int, int, int)? _rulesAsked;
  GcPreview? _rules;
  Object? _rulesError;
  GcPreview? _manual;
  Object? _manualError;
  bool _cleaning = false;

  @override
  void initState() {
    super.initState();
    _askManual();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final d = AdminScope.of(context);
    if (d.settings == null) return;
    final r = (
      d.value('history', 'keepLast')! as int,
      d.value('history', 'keepHours')! as int,
      d.value('history', 'keepDays')! as int,
    );
    if (r == _rulesAsked) return;
    final first = _rulesAsked == null;
    _rulesAsked = r;
    _rulesTimer?.cancel();
    if (first) {
      _askRules(r);
    } else {
      _rulesTimer = Timer(widget.previewDelay, () => _askRules(r));
    }
  }

  @override
  void dispose() {
    _rulesTimer?.cancel();
    _keepTimer?.cancel();
    _keep.dispose();
    super.dispose();
  }

  Future<void> _askRules((int, int, int) r) async {
    final api = HubStateScope.read(context).api;
    try {
      final p = await api.gcPreview(
        history: HistorySettings(keepLast: r.$1, keepHours: r.$2, keepDays: r.$3),
      );
      if (mounted && _rulesAsked == r) {
        setState(() {
          _rules = p;
          _rulesError = null;
        });
      }
    } on Object catch (e) {
      if (!mounted || _rulesAsked != r) return;
      failed = true;
      setState(() => _rulesError = e);
    }
  }

  @override
  void retryFailed() {
    if (_manualError != null) unawaited(_askManual());
    if (_rulesError != null && _rulesAsked != null) unawaited(_askRules(_rulesAsked!));
  }

  void _keepChanged(int? n) {
    _keepTimer?.cancel();
    if (n != null) _keepTimer = Timer(widget.previewDelay, _askManual);
  }

  Future<void> _askManual() async {
    final n = CleanupKeep.parse(_keep.text);
    if (n == null) return;
    final api = HubStateScope.read(context).api;
    GcPreview? preview;
    Object? error;
    try {
      preview = await api.gcPreview(keep: n);
    } on Object catch (e) {
      error = e;
    }
    // an answer for a number that is no longer there does not count
    if (!mounted || CleanupKeep.parse(_keep.text) != n) return;
    if (error != null) failed = true;
    setState(() {
      _manual = preview;
      _manualError = error;
    });
  }

  Future<void> _clean() async {
    final n = CleanupKeep.parse(_keep.text);
    final p = _manual;
    if (n == null || p == null) return;
    final s = context.s;
    final d = AdminScope.read(context);
    if (!await confirmCleanup(context, keep: n, preview: p) || !mounted) return;
    setState(() => _cleaning = true);
    try {
      final r = await d.app.api.gc(keep: n);
      if (mounted) toast(context, s.cleanup.done(r.generations, s.fmt.size(r.bytes)));
      unawaited(d.reloadUsage());
      unawaited(_askManual());
      if (_rulesAsked != null) unawaited(_askRules(_rulesAsked!));
    } on Object catch (e) {
      if (mounted) toastError(context, e);
    } finally {
      if (mounted) setState(() => _cleaning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s.admin;
    return MsStack(
      gap: 32,
      children: [
        const _Disk(),
        MsStack(
          children: [
            MsSectionHead(s.retention),
            MsList(
              children: [
                NumberSetting(
                  section: 'history',
                  field: 'keepLast',
                  label: s.keepLast,
                  hint: s.keepLastHint,
                  unit: s.unitGenerations,
                  text: (v) => '$v',
                ),
                NumberSetting(
                  section: 'history',
                  field: 'keepHours',
                  label: s.keepHours,
                  hint: s.keepHoursHint,
                  unit: s.unitHours,
                  text: (v) => s.hours(v! as int),
                ),
                NumberSetting(
                  section: 'history',
                  field: 'keepDays',
                  label: s.keepDays,
                  hint: s.keepDaysHint,
                  unit: s.unitDays,
                  text: (v) => s.days(v! as int),
                ),
              ],
            ),
          ],
        ),
        _RulesPreview(preview: _rules, error: _rulesError),
        MsStack(
          children: [
            MsSectionHead(s.space),
            MsList(
              children: [
                const _MinFreeRow(),
                CleanupForm(
                  controller: _keep,
                  preview: _manual,
                  busy: _cleaning,
                  error: _manualError == null ? null : errorText(context.s, _manualError!),
                  onKeep: _keepChanged,
                  onClean: _clean,
                  onRetry: _askManual,
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

/// Hub disk and space per server.
class _Disk extends StatelessWidget {
  const _Disk();

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    final app = HubStateScope.of(context);
    final s = context.s;
    final a = s.admin;
    final u = d.usage;
    final disk = u?.disk ?? app.hub?.disk;
    final level = disk == null ? DiskLevel.fine : DiskLevel.of(disk);
    MsText quiet(String t) => MsText(t, tone: MsTextTone.secondary);
    return MsPane(
      child: MsStack(
        children: [
          if (disk != null) ...[
            MsWrap(
              gap: 12,
              children: [
                MsText(s.fmt.size(disk.free), role: MsTextRole.headline),
                MsStack(
                  gap: 0,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MsText(a.diskFreeOf(s.fmt.size(disk.total))),
                    MsText(
                      [
                        switch (level) {
                          DiskLevel.full => a.diskFull,
                          DiskLevel.low => a.diskAlmostFull,
                          DiskLevel.fine => a.diskOk,
                        },
                        a.diskThreshold(s.fmt.size(disk.minFree)),
                      ].join(', '),
                      tone: switch (level) {
                        DiskLevel.full => MsTextTone.error,
                        DiskLevel.low => MsTextTone.stale,
                        DiskLevel.fine => MsTextTone.secondary,
                      },
                    ),
                  ],
                ),
              ],
            ),
            MsProgress(
              value: diskUsed(disk),
              flat: true,
              semanticLabel: a.diskCard,
              valueLabel: s.fmt.percentSpaced(diskUsed(disk)),
              tone: level.tone,
            ),
          ],
          if (u == null)
            quiet(d.usageError == null ? a.usagePending : errorText(s, d.usageError!))
          else ...[
            quiet(a.hubUses(s.fmt.size(u.blobs + u.dl))),
            Semantics(
              container: true,
              explicitChildNodes: true,
              label: a.perServer,
              child: MsFacts([
                for (final (name, bytes) in _perServer(app, u)) MsFact(name, s.fmt.size(bytes)),
                MsFact(a.other, s.fmt.size(u.dl)),
              ]),
            ),
          ],
        ],
      ),
    );
  }

  /// Name and space of each server, the largest first.
  List<(String, int)> _perServer(HubState app, HubUsage u) => [
    for (final sp in app.spaces)
      if (u.spaces[sp.id] case final x?) (sp.name, x.referenced),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
}

/// Cleanup preview with the draft rules.
class _RulesPreview extends StatelessWidget {
  const _RulesPreview({required this.preview, required this.error});

  final GcPreview? preview;
  final Object? error;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final a = s.admin;
    final p = preview;
    String freed(int bytes) => bytes == 0 ? a.freedNone : a.approx(s.fmt.size(bytes));
    MsText total(String t) => MsText(t, role: MsTextRole.label);
    Widget table(GcPreview p) => MsTable(
      semanticLabel: a.preview,
      columns: [
        MsTableColumn(a.colServer, flex: 2),
        MsTableColumn(a.colNow),
        MsTableColumn(a.colAfter),
        MsTableColumn(a.colFreed, flex: 2),
      ],
      rows: [
        for (final r in p.spaces)
          [
            MsText([r.name, if (r.ownRules) s.cleanup.ownRules].join(', ')),
            MsText('${r.now}'),
            MsText('${r.after}'),
            MsText(freed(r.bytes)),
          ],
        [total(a.total), total('${p.now}'), total('${p.after}'), total(freed(p.bytes))],
      ],
    );
    // the same, one below the other, where the columns would be squeezed
    Widget rows(GcPreview p) => MsList(
      semanticLabel: a.preview,
      children: [
        for (final (name, now, after, bytes, own) in [
          for (final r in p.spaces) (r.name, r.now, r.after, r.bytes, r.ownRules),
          (a.total, p.now, p.after, p.bytes, false),
        ])
          MsListRow(
            title: name,
            meta: [
              now == after ? s.versions.count(now) : s.cleanup.fromTo(now, after),
              if (bytes > 0) s.fmt.size(bytes),
              if (own) s.cleanup.ownRules,
            ],
          ),
      ],
    );
    final least = PixelScope.of(context).d(MediaQuery.textScalerOf(context).scale(520));
    return Semantics(
      liveRegion: true,
      container: true,
      child: MsStack(
        children: [
          MsSectionHead(a.preview, text: a.previewLead),
          if (p == null)
            error == null
                ? MsLoading(label: s.actions.loading, child: const MsSkeleton())
                : MsText('${a.previewError}: ${errorText(s, error!)}', tone: MsTextTone.error)
          else
            LayoutBuilder(builder: (context, box) => box.maxWidth < least ? rows(p) : table(p)),
          MsText(a.previewNote, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
        ],
      ),
    );
  }
}

/// Minimum free space: GB or % of the disk, with today's value.
class _MinFreeRow extends StatelessWidget {
  const _MinFreeRow();

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    final app = HubStateScope.of(context);
    final s = context.s;
    final a = s.admin;
    final disk = d.usage?.disk ?? app.hub?.disk;
    final gib = d.value('disk', 'minFreeGiB')! as int;
    final pct = d.value('disk', 'minFreePercent')! as int;
    final env = d.system?.minFreeEnv;
    String? today;
    if (disk != null) {
      final rule = DiskSettings(minFreeGiB: gib, minFreePercent: pct);
      final bytes = rule.thresholdFor(disk.total);
      // multiplication, not `<< 30`: in JavaScript the shift is 32-bit
      final byGib = gib * gibBytes >= disk.total ~/ 100 * pct;
      today = a.todayWorth(
        s.fmt.size(bytes),
        byGib ? a.ruleGb(gib) : a.rulePercent(pct, s.fmt.size(disk.total)),
      );
    }
    return MsSettingRow(
      title: a.minFree,
      description: a.minFreeHint,
      wideControl: true,
      control: MsWrap(
        children: [
          NumberInput(
            section: 'disk',
            field: 'minFreeGiB',
            semanticLabel: '${a.minFree} GB',
            unit: 'GB',
          ),
          MsText(a.or, tone: MsTextTone.secondary),
          NumberInput(
            section: 'disk',
            field: 'minFreePercent',
            semanticLabel: '${a.minFree} %',
            unit: a.unitPercentDisk,
          ),
        ],
      ),
      below: feet([
        if (today != null) MsText(today, role: MsTextRole.bodyS),
        if (env != null)
          MsText(a.minFreeEnv(s.fmt.size(env)), role: MsTextRole.bodyS, tone: MsTextTone.stale),
        fieldFoot(
          context,
          section: 'disk',
          field: 'minFreeGiB',
          text: (v) => a.gigabytes(v! as int),
        ),
        fieldFoot(
          context,
          section: 'disk',
          field: 'minFreePercent',
          text: (v) => a.percent(v! as int),
        ),
      ]),
    );
  }
}
