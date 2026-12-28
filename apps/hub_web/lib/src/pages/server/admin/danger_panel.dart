// Deletion of the server, by typing its name; blocked while a lock is live.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../router.dart';
import '../../../shell/feedback.dart';
import '../../../state/hub_state.dart';

class DangerPanel extends StatefulWidget {
  const DangerPanel({required this.space, required this.details});
  final SpaceSummary space;
  final SpaceDetails details;

  @override
  State<DangerPanel> createState() => _DangerPanelState();
}

class _DangerPanelState extends State<DangerPanel> {
  bool _busy = false;

  Future<void> _delete() async {
    final s = context.s;
    final a = s.server.admin;
    final sp = widget.space;
    final ok = await confirmByName(
      context,
      title: a.deleteTitle(sp.name),
      body: MsText(a.deleteBody(sp.name)),
      name: sp.name,
      confirmLabel: a.deleteConfirm(sp.name),
      help: a.deleteHelp,
    );
    if (!ok || !mounted) return;
    final app = HubStateScope.read(context);
    final router = GoRouter.of(context);
    setState(() => _busy = true);
    try {
      await app.api.deleteSpace(sp.id);
      if (!mounted) return;
      toast(context, a.deleted(sp.name));
      router.go(HubRoutes.overview);
      await app.refreshSpaces();
    } on Object catch (e) {
      if (mounted) {
        toastError(context, e);
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = HubStateScope.of(context);
    final s = context.s;
    final a = s.server.admin;
    final f = s.fmt;
    final sp = widget.space;
    final u = widget.details.usage;
    final l = sp.lock;
    final live = l != null && !l.stale;
    return MsPanel(
      title: a.dangerTitle,
      semanticLabel: a.dangerTitle,
      child: MsStack(
        gap: 12,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MsText(a.deleteServer, weight: 700),
          MsText.small(
            a.deleteText(sp.name, u?.generations, u == null ? null : f.size(u.logical)),
            tone: MsTextTone.secondary,
          ),
          if (live)
            MsAlert(
              tone: MsAlertTone.err,
              title: a.blockedTitle,
              text: a.blockedText(l.name, f.duration(app.now().difference(app.localTime(l.since)))),
            ),
          MsButton(
            label: a.deleteButton(sp.name),
            variant: MsButtonVariant.danger,
            icon: const MsIcon(MsIcons.trash),
            loading: _busy,
            onPressed: _busy || live ? null : _delete,
          ),
        ],
      ),
    );
  }
}
