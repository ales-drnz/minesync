// Space of the server on the hub, and the cleanup of its old versions.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart' show CleanupForm, confirmCleanup;

import '../../../l10n/l10n.dart';
import '../../../state/hub_state.dart';
import '../../../state/retry_when_online.dart';
import '../../../widgets/feedback.dart';
import '../server_data.dart';

class DiskPanel extends StatefulWidget {
  const DiskPanel({super.key, required this.space, required this.details});
  final SpaceSummary space;
  final SpaceDetails details;

  @override
  State<DiskPanel> createState() => _DiskPanelState();
}

class _DiskPanelState extends State<DiskPanel> with RetryWhenOnline {
  final _keep = TextEditingController(text: '${CleanupKeep.preset}');
  late Future<HubUsage> _usage;
  GcPreview? _preview;
  String? _error;
  Timer? _debounce;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _usage = watched(HubStateScope.read(context).api.usage());
    unawaited(_count(CleanupKeep.preset));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _keep.dispose();
    super.dispose();
  }

  Future<void> _count(int keep) async {
    try {
      final p = await HubStateScope.read(context).api.gcPreview(space: widget.space.id, keep: keep);
      if (!mounted || CleanupKeep.parse(_keep.text) != keep) return;
      setState(() {
        _preview = p;
        _error = null;
      });
    } on Object catch (e) {
      // an answer for a number that is no longer there does not count
      if (!mounted || CleanupKeep.parse(_keep.text) != keep) return;
      failed = true;
      setState(() => _error = errorText(context.s, e));
    }
  }

  @override
  void retryFailed() {
    _usage = watched(HubStateScope.read(context).api.usage());
    final keep = CleanupKeep.parse(_keep.text);
    if (_error != null && keep != null) unawaited(_count(keep));
  }

  void _changed(int? keep) {
    _debounce?.cancel();
    setState(() {
      _preview = null;
      _error = null;
    });
    if (keep != null) {
      _debounce = Timer(const Duration(milliseconds: 300), () => _count(keep));
    }
  }

  Future<void> _clean() async {
    final s = context.s;
    final keep = CleanupKeep.parse(_keep.text)!;
    if (!await confirmCleanup(context, space: widget.space, keep: keep, preview: _preview!)) return;
    if (!mounted) return;
    final app = HubStateScope.read(context);
    setState(() => _busy = true);
    try {
      final r = await app.api.gc(space: widget.space.id, keep: keep);
      if (!mounted) return;
      toast(context, s.cleanup.done(r.generations, s.fmt.size(r.bytes)));
      await Future.wait([app.refreshSpaces(), ServerData.of(app, widget.space.id).reloadDetails()]);
      if (!mounted) return;
      setState(() {
        _preview = null;
        _usage = app.api.usage();
      });
      await _count(keep);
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
      gap: 0,
      children: [
        MsSectionHead(a.diskTitle),
        MsPane(
          child: u == null
              ? MsText(a.usagePending)
              : MsStack(
                  gap: 12,
                  children: [
                    MsText.rich([
                      MsSpan(s.versions.count(u.generations), strong: true),
                      MsSpan(', ${a.total(f.size(u.logical))}, '),
                      MsSpan(a.used(f.size(u.referenced)), strong: true),
                    ]),
                    FutureBuilder<HubUsage>(
                      future: _usage,
                      builder: (context, snap) {
                        final hub = snap.data;
                        if (hub == null || hub.blobs <= 0) return const SizedBox.shrink();
                        final share = (u.referenced / hub.blobs).clamp(0.0, 1.0);
                        final text = a.shareOfHub(f.percentSpaced(share), f.size(hub.blobs));
                        return MsProgress(
                          value: share,
                          flat: true,
                          semanticLabel: text,
                          detail: text,
                        );
                      },
                    ),
                  ],
                ),
        ),
        SizedBox(height: PixelScope.of(context).d(8)),
        MsList(
          children: [
            CleanupForm(
              space: widget.space,
              controller: _keep,
              preview: _preview,
              error: _error,
              busy: _busy,
              onKeep: _changed,
              onClean: _clean,
              onRetry: () => _count(CleanupKeep.parse(_keep.text)!),
            ),
          ],
        ),
      ],
    );
  }
}
