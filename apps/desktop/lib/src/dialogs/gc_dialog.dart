// Manual cleanup of the hub disk.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';
import 'package:ms_views/ms_views.dart';

import '../l10n/l10n.dart';
import '../screens/errors.dart';
import '../state/app_state.dart';

/// «Clean up…» (admin): preview of what is removed, confirmation, cleanup
/// and notification with the result.
Future<void> showGcDialog(BuildContext context) async {
  final app = AppStateScope.read(context);
  final s = context.s;
  final r = await showMsDialog<GcReport>(
    context: context,
    builder: (_) => GcDialog(preview: app.gcPreview, run: app.runGc),
  );
  if (r != null && context.mounted) {
    toast(context, s.cleanup.done(r.generations, s.fmt.size(r.bytes)));
  }
}

class GcDialog extends StatefulWidget {
  const GcDialog({super.key, required this.preview, required this.run});

  final Future<GcPreview> Function(int keep) preview;
  final Future<GcReport> Function(int keep) run;

  @override
  State<GcDialog> createState() => _GcDialogState();
}

class _GcDialogState extends State<GcDialog> {
  final _keep = TextEditingController(text: '${CleanupKeep.preset}');
  GcPreview? _preview;
  Object? _error;
  var _running = false;

  /// Waits for the end of the typing.
  Timer? _typing;

  /// Latest request: an old response does not overwrite the new one.
  var _ask = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load(CleanupKeep.preset));
  }

  @override
  void dispose() {
    _typing?.cancel();
    _keep.dispose();
    super.dispose();
  }

  void _onKeep(int? keep) {
    _typing?.cancel();
    _ask++;
    setState(() {
      _preview = null;
      _error = null;
    });
    if (keep != null) _typing = Timer(const Duration(milliseconds: 300), () => _load(keep));
  }

  Future<void> _load(int keep) async {
    final ask = ++_ask;
    try {
      final p = await widget.preview(keep);
      if (mounted && ask == _ask) setState(() => _preview = p);
    } on Object catch (e) {
      if (mounted && ask == _ask) setState(() => _error = e);
    }
  }

  Future<void> _run(int keep, GcPreview preview) async {
    if (!await confirmCleanup(context, keep: keep, preview: preview) || !mounted) return;
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final r = await widget.run(keep);
      if (mounted) Navigator.of(context).pop(r);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _running = false;
          _error = e;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final keep = CleanupKeep.parse(_keep.text);
    final p = _preview;
    final error = _error;
    void close() => Navigator.of(context).pop();
    return MsDialog(
      title: s.home.gcTitle,
      icon: MsIcons.trash,
      onDismiss: _running ? null : close,
      body: MsList(
        children: [
          CleanupForm(
            controller: _keep,
            preview: p,
            onKeep: _onKeep,
            showButton: false,
            busy: _running,
            error: error == null ? null : '${s.cleanup.failed}. ${errorText(s, error)}',
          ),
        ],
      ),
      actions: [
        MsButton(label: s.actions.cancel, onPressed: _running ? null : close),
        MsButton(
          label: s.cleanup.button(null),
          variant: MsButtonVariant.danger,
          loading: _running,
          onPressed: _running || keep == null || p == null || cleanupOutcome(p, null).versions <= 0
              ? null
              : () => _run(keep, p),
        ),
      ],
    );
  }
}
