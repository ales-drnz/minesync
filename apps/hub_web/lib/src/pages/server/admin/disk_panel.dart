// Disk and cleanup with preview.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../shell/feedback.dart';
import '../../../state/hub_state.dart';
import '../server_data.dart';

class DiskPanel extends StatefulWidget {
  const DiskPanel({required this.space, required this.details});
  final SpaceSummary space;
  final SpaceDetails details;

  @override
  State<DiskPanel> createState() => _DiskPanelState();
}

class _DiskPanelState extends State<DiskPanel> {
  final _keep = TextEditingController(text: '${CleanupKeep.preset}');
  Future<GcPreview>? _preview;
  Future<HubUsage>? _usage;
  Timer? _debounce;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final api = HubStateScope.read(context).api;
    _usage = api.usage();
    _refreshPreview();
    _keep.addListener(() {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 300), () {
        if (mounted) setState(_refreshPreview);
      });
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _keep.dispose();
    super.dispose();
  }

  int? get _keepN => CleanupKeep.parse(_keep.text);

  void _refreshPreview() {
    final k = _keepN;
    _preview = k == null
        ? null
        : HubStateScope.read(context).api.gcPreview(space: widget.space.id, keep: k);
  }

  Future<void> _clean(GcPreviewRow row) async {
    final s = context.s;
    final a = s.server.admin;
    final f = s.fmt;
    final keep = _keepN!;
    final ok = await showMsDialog<bool>(
      context: context,
      builder: (c) => MsDialog(
        title: s.cleanup.confirmTitle(widget.space.name),
        icon: const MsIcon(MsIcons.trash),
        tone: MsDialogTone.danger,
        step: a.irreversible,
        onDismiss: () => Navigator.of(c).pop(false),
        body: MsText(
          s.cleanup.confirmBody(
            widget.space.name,
            keep: keep,
            versions: row.now - row.after,
            size: f.size(row.bytes),
          ),
        ),
        actions: [
          MsButton(label: s.actions.cancel, onPressed: () => Navigator.of(c).pop(false)),
          MsButton(
            label: s.cleanup.run,
            variant: MsButtonVariant.danger,
            onPressed: () => Navigator.of(c).pop(true),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final app = HubStateScope.read(context);
    setState(() => _busy = true);
    try {
      final r = await app.api.gc(space: widget.space.id, keep: keep);
      if (!mounted) return;
      toast(context, s.cleanup.done(r.generations, f.size(r.bytes)));
      await Future.wait([app.refreshSpaces(), ServerData.of(app, widget.space.id).reloadDetails()]);
      if (mounted) {
        setState(() {
          _refreshPreview();
          _usage = app.api.usage();
        });
      }
    } on Object catch (e) {
      if (mounted) toastError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final a = s.server.admin;
    final f = s.fmt;
    final u = widget.details.usage;
    final g = PixelScope.of(context);
    return MsPanel(
      title: a.diskTitle,
      child: MsStack(
        gap: 16,
        children: [
          if (u == null)
            MsText.small(a.usagePending, tone: MsTextTone.secondary)
          else ...[
            MsRow(
              gap: 24,
              children: [
                MsStack(
                  gap: 2,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MsText.h2(f.size(u.logical)),
                    MsText.small(s.versions.count(u.generations), tone: MsTextTone.secondary),
                  ],
                ),
                MsStack(
                  gap: 2,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MsText.h2(f.size(u.referenced)),
                    MsText.small(a.reallyUsed, tone: MsTextTone.secondary),
                  ],
                ),
              ],
            ),
            FutureBuilder<HubUsage>(
              future: _usage,
              builder: (context, snap) {
                final hub = snap.data;
                if (hub == null || hub.blobs <= 0) return const SizedBox.shrink();
                final frac = (u.referenced / hub.blobs).clamp(0.0, 1.0);
                return MsStack(
                  gap: 4,
                  children: [
                    MsProgress(value: frac, semanticLabel: a.shareBar),
                    MsProgressMeta(
                      start: MsText.small(
                        a.shareOfHub(f.percentSpaced(frac)),
                        tone: MsTextTone.secondary,
                      ),
                      end: MsText.small(a.hubTotal(f.size(hub.blobs)), tone: MsTextTone.secondary),
                    ),
                  ],
                );
              },
            ),
          ],
          MsRow(
            gap: 8,
            children: [
              MsText(s.cleanup.keepBefore, tone: MsTextTone.secondary),
              SizedBox(
                width: g.d(72),
                child: MsTextInput(
                  controller: _keep,
                  mono: true,
                  keyboardType: TextInputType.number,
                  error: _keepN == null,
                  semanticLabel: s.cleanup.keepLabel,
                ),
              ),
              MsText(s.cleanup.keepAfter, tone: MsTextTone.secondary),
            ],
          ),
          FutureBuilder<GcPreview>(
            future: _preview,
            builder: (context, snap) {
              // with an invalid number the old outcome no longer applies
              final row = _preview == null
                  ? null
                  : snap.data?.spaces.where((r) => r.id == widget.space.id).firstOrNull;
              final removes = row == null ? 0 : row.now - row.after;
              return MsRow(
                gap: 12,
                children: [
                  MsButton(
                    label: a.gcButton(widget.space.name),
                    icon: const MsIcon(MsIcons.trash),
                    loading: _busy,
                    onPressed: _busy || row == null || removes <= 0 ? null : () => _clean(row),
                  ),
                  MsText.small(
                    _preview == null
                        ? s.cleanup.keepInvalid
                        : snap.hasError
                        ? errorText(s, snap.error!)
                        : row == null
                        ? s.actions.loading
                        : removes <= 0
                        ? s.cleanup.nothing
                        : s.cleanup.wouldFree(removes, f.size(row.bytes)),
                    tone: MsTextTone.secondary,
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
