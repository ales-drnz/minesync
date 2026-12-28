// Disk and cleanup with preview.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../widgets/feedback.dart';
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
    final ok = await showMsConfirm(
      context: context,
      steps: [
        MsConfirmStep(
          title: s.cleanup.confirmTitle(widget.space.name),
          body: MsText(
            s.cleanup.confirmBody(
              widget.space.name,
              keep: keep,
              versions: row.now - row.after,
              size: f.size(row.bytes),
            ),
          ),
          cancelLabel: s.actions.cancel,
          confirmLabel: s.cleanup.run,
          step: a.irreversible,
          icon: MsIcons.trash,
        ),
      ],
    );
    if (!ok || !mounted) return;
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
    return MsStack(
      children: [
        MsSectionHead(a.diskTitle),
        if (u == null)
          MsText(a.usagePending, tone: MsTextTone.secondary)
        else ...[
          MsStats(
            children: [
              MsStat(value: f.size(u.logical), label: s.versions.count(u.generations)),
              MsStat(value: f.size(u.referenced), label: a.reallyUsed),
            ],
          ),
          FutureBuilder<HubUsage>(
            future: _usage,
            builder: (context, snap) {
              final hub = snap.data;
              if (hub == null || hub.blobs <= 0) return const SizedBox.shrink();
              final frac = (u.referenced / hub.blobs).clamp(0.0, 1.0);
              return MsProgress(
                value: frac,
                flat: true,
                semanticLabel: a.shareBar,
                detail: '${a.shareOfHub(f.percentSpaced(frac))}, ${a.hubTotal(f.size(hub.blobs))}',
              );
            },
          ),
        ],
        MsTextInput(
          controller: _keep,
          label: s.cleanup.keepLabel,
          width: 88,
          unit: s.cleanup.unit,
          keyboardType: TextInputType.number,
          error: _keepN == null ? s.cleanup.keepInvalid : null,
        ),
        FutureBuilder<GcPreview>(
          future: _preview,
          builder: (context, snap) {
            // with an invalid number the old outcome no longer applies
            final row = _preview == null
                ? null
                : snap.data?.spaces.where((r) => r.id == widget.space.id).firstOrNull;
            final removes = row == null ? 0 : row.now - row.after;
            final button = MsButton(
              label: a.gcButton(widget.space.name),
              icon: MsIcons.trash,
              loading: _busy,
              onPressed: _busy || row == null || removes <= 0 ? null : () => _clean(row),
            );
            return MsWrap(
              gap: 12,
              children: [
                button,
                if (_preview != null)
                  MsText(
                    snap.hasError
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
    );
  }
}
