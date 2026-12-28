// History and disk: hub disk with the space per server (`/usage`), retention
// rules with the live preview (`POST /gc/preview` with the draft rules), free
// space threshold (the higher of the two values applies), manual cleanup
// «keep the last» N with confirmation.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../state/hub_state.dart';
import '../../../widgets/feedback.dart';
import '../admin_data.dart';
import '../widgets/disk_level.dart';
import '../widgets/setting_inputs.dart';
import '../widgets/setting_row.dart';

class HistorySection extends StatefulWidget {
  const HistorySection({super.key, this.previewDelay = const Duration(milliseconds: 400)});

  /// Wait after the last edit before asking for a preview.
  final Duration previewDelay;

  @override
  State<HistorySection> createState() => _HistorySectionState();
}

class _HistorySectionState extends State<HistorySection> {
  final _keep = TextEditingController(text: '${CleanupKeep.preset}');
  String? _keepError;
  Timer? _rulesTimer;
  Timer? _keepTimer;
  (int, int, int)? _rulesAsked;
  GcPreview? _rules;
  Object? _rulesError;
  GcPreview? _manual;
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
      if (mounted && _rulesAsked == r) setState(() => _rulesError = e);
    }
  }

  int? get _keepN => CleanupKeep.parse(_keep.text);

  void _keepChanged(String _) {
    final s = context.s.cleanup;
    setState(() => _keepError = _keepN == null ? s.keepInvalid : null);
    _keepTimer?.cancel();
    if (_keepN != null) _keepTimer = Timer(widget.previewDelay, _askManual);
  }

  Future<void> _askManual() async {
    final n = _keepN;
    if (n == null) return;
    final api = HubStateScope.read(context).api;
    try {
      final p = await api.gcPreview(keep: n);
      if (mounted && _keepN == n) setState(() => _manual = p);
    } on Object {
      if (mounted) setState(() => _manual = null);
    }
  }

  Future<void> _clean() async {
    final n = _keepN;
    if (n == null) return;
    final s = context.s;
    final d = AdminScope.read(context);
    final p = _manual;
    final ok = await showMsConfirm(
      context: context,
      steps: [
        MsConfirmStep(
          title: s.cleanup.confirmTitle(null),
          body: MsText(
            s.cleanup.confirmBody(
              null,
              keep: n,
              versions: p == null ? 0 : p.now - p.after,
              size: s.fmt.size(p?.bytes ?? 0),
            ),
          ),
          cancelLabel: s.actions.cancel,
          confirmLabel: s.cleanup.run,
          icon: MsIcons.trash,
        ),
      ],
    );
    if (!ok || !mounted) return;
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
    String gens(Object? v) => '$v';
    return MsStack(
      gap: 32,
      children: [
        const _Disk(),
        MsList(
          children: [
            NumberSetting(
              section: 'history',
              field: 'keepLast',
              label: s.keepLast,
              hint: s.keepLastHint,
              unit: s.unitGenerations,
              text: gens,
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
        _RulesPreview(preview: _rules, error: _rulesError),
        MsList(children: [const _MinFreeRow(), _manualRow(context)]),
      ],
    );
  }

  Widget _manualRow(BuildContext context) {
    final s = context.s;
    final a = s.admin;
    final p = _manual;
    return MsSettingRow(
      title: a.manual,
      description: a.manualHint,
      below: MsStack(
        gap: 12,
        children: [
          MsTextInput(
            controller: _keep,
            width: 88,
            unit: s.cleanup.unit,
            error: _keepError,
            help: a.defaultIs('${CleanupKeep.preset}'),
            keyboardType: TextInputType.number,
            semanticLabel: s.cleanup.keepLabel,
            onChanged: _keepChanged,
          ),
          MsWrap(
            gap: 12,
            children: [
              MsButton(
                label: a.manualButton,
                icon: MsIcons.trash,
                loading: _cleaning,
                onPressed: _cleaning || _keepN == null ? null : _clean,
              ),
              if (p != null)
                MsText(
                  p.bytes > 0 || p.now > p.after
                      ? s.cleanup.wouldFree(p.now - p.after, s.fmt.size(p.bytes))
                      : s.cleanup.nothing,
                  tone: MsTextTone.secondary,
                ),
            ],
          ),
        ],
      ),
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
    MsText small(String t) => MsText(t, role: MsTextRole.bodyS, tone: MsTextTone.secondary);
    return MsColumns(
      minWidth: 300,
      children: [
        if (disk != null)
          (
            1,
            MsStack(
              gap: 8,
              children: [
                MsProgress(
                  value: diskUsed(disk),
                  label: a.diskCard,
                  valueLabel: s.fmt.percentSpaced(diskUsed(disk)),
                  tone: diskTone(disk),
                  detail: switch (diskTone(disk)) {
                    MsTone.error => a.diskFull,
                    MsTone.stale => a.diskAlmostFull,
                    _ => a.diskOk,
                  },
                ),
                MsText.rich([
                  for (final (t, b) in a.diskFreeOf(s.fmt.size(disk.free), s.fmt.size(disk.total)))
                    MsSpan(t, strong: b),
                ], role: MsTextRole.bodyS),
                small(a.diskThreshold(s.fmt.size(disk.minFree))),
                if (u != null) small(a.hubUses(s.fmt.size(u.blobs + u.dl))),
              ],
            ),
          ),
        (
          1,
          u == null
              ? small(d.usageError == null ? a.usagePending : errorText(s, d.usageError!))
              : _perServer(context, u),
        ),
      ],
    );
  }

  Widget _perServer(BuildContext context, HubUsage u) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final rows = [
      for (final sp in app.spaces)
        if (u.spaces[sp.id] != null) (sp.name, u.spaces[sp.id]!.referenced),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    rows.add((s.admin.other, u.dl));
    final top = rows.fold(1, (m, r) => r.$2 > m ? r.$2 : m);
    return MsStack(
      gap: 12,
      children: [
        MsText(s.admin.perServer, role: MsTextRole.label),
        for (final (name, bytes) in rows)
          MsStack(
            gap: 4,
            children: [
              ExcludeSemantics(
                child: Row(
                  spacing: PixelScope.of(context).d(12),
                  children: [
                    Expanded(child: MsText(name)),
                    MsText(s.fmt.size(bytes), role: MsTextRole.label),
                  ],
                ),
              ),
              MsProgress(
                value: bytes / top,
                flat: true,
                semanticLabel: '$name, ${s.fmt.size(bytes)}',
              ),
            ],
          ),
      ],
    );
  }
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
    String freed(int bytes) => bytes == 0 ? '0' : a.approx(s.fmt.size(bytes));
    MsText total(String t) => MsText(t, role: MsTextRole.label);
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
          else ...[
            for (final r in p.spaces.where((r) => r.after < r.now))
              MsProgress(
                value: r.now == 0 ? 0 : r.after / r.now,
                flat: true,
                label: a.previewRow(r.name, r.now, r.after),
              ),
            MsTable(
              semanticLabel: a.preview,
              minWidth: 440,
              columns: [
                MsTableColumn(a.colServer, flex: 2),
                MsTableColumn(a.colNow),
                MsTableColumn(a.colAfter),
                MsTableColumn(a.colFreed, width: 160),
              ],
              rows: [
                for (final r in p.spaces)
                  [
                    MsWrap(children: [MsText(r.name), if (r.ownRules) MsChip(s.cleanup.ownRules)]),
                    MsText('${r.now}'),
                    MsText('${r.after}'),
                    MsText(freed(r.bytes)),
                  ],
                [total(a.total), total('${p.now}'), total('${p.after}'), total(freed(p.bytes))],
              ],
            ),
          ],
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
    final defG = d.defaultOf('disk', 'minFreeGiB')! as int;
    final defP = d.defaultOf('disk', 'minFreePercent')! as int;
    return MsSettingRow(
      title: a.minFree,
      description: a.minFreeHint,
      below: MsStack(
        gap: 8,
        children: [
          MsWrap(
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
          if (today != null) MsText(today, role: MsTextRole.bodyS),
          if (env != null)
            MsText(a.minFreeEnv(s.fmt.size(env)), role: MsTextRole.bodyS, tone: MsTextTone.stale),
          ?fieldFoot(
            context,
            section: 'disk',
            field: 'minFreeGiB',
            text: (v) => a.gigabytes(v! as int),
            defaultText: a.minFreeDefault(defG, defP),
          ),
          ?fieldFoot(
            context,
            section: 'disk',
            field: 'minFreePercent',
            text: (v) => a.percent(v! as int),
            defaultText: '',
          ),
        ],
      ),
    );
  }
}
