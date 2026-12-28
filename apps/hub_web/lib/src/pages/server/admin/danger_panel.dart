// Deletion of the server, by typing its name; blocked while a lock is live.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../router.dart';
import '../../../widgets/feedback.dart';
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
    final ok = await showMsConfirm(
      context: context,
      steps: [
        MsConfirmStep(
          title: a.deleteTitle(sp.name),
          body: MsText(a.deleteBody(sp.name)),
          cancelLabel: s.actions.cancel,
          confirmLabel: a.deleteConfirm(sp.name),
          icon: MsIcons.trash,
          typed: MsTypedName(
            expected: sp.name,
            label: '${s.actions.typeBefore}${sp.name}${s.actions.typeAfter}',
            help: a.deleteHelp,
          ),
        ),
      ],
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
    return MsStack(
      gap: 0,
      children: [
        MsSectionHead(a.dangerTitle),
        if (live)
          Padding(
            padding: EdgeInsets.only(bottom: PixelScope.of(context).d(8)),
            child: MsAlert(
              tone: MsTone.play,
              icon: MsIcons.lock,
              title: a.blockedTitle,
              text: a.blockedText(l.name, f.duration(app.now().difference(app.localTime(l.since)))),
            ),
          ),
        MsPane(
          child: MsStack(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MsText(a.deleteText(sp.name, u?.generations, u == null ? null : f.size(u.logical))),
              MsButton(
                label: a.deleteButton(sp.name),
                variant: MsButtonVariant.danger,
                size: MsButtonSize.medium,
                icon: MsIcons.trash,
                loading: _busy,
                onPressed: _busy || live ? null : _delete,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
