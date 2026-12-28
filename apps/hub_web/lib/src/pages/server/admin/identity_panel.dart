// Icon, name, profile and id of the server.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../api/hub_api.dart';
import '../../../l10n/l10n.dart';
import '../../../widgets/feedback.dart';
import '../../../widgets/page.dart';
import 'patch.dart';

class IdentityPanel extends StatefulWidget {
  const IdentityPanel({super.key, required this.space});
  final SpaceSummary space;

  @override
  State<IdentityPanel> createState() => _IdentityPanelState();
}

class _IdentityPanelState extends State<IdentityPanel> {
  late final _name = TextEditingController(text: widget.space.name);
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _rename() async {
    final a = context.s.server.admin;
    final n = _name.text.trim();
    if (n.isEmpty) {
      setState(() => _error = a.nameRequired);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await patchServer(context, widget.space.id, SpacePatch(name: n), a.renamed(n));
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorText(context.s, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final a = s.server.admin;
    final sp = widget.space;
    final changed = _name.text.trim() != sp.name && _name.text.trim().isNotEmpty;
    return MsStack(
      gap: 0,
      children: [
        MsSectionHead(a.identityTitle),
        MsList(
          children: [
            MsSettingRow(
              title: a.icon,
              description: a.iconHint,
              control: SpaceIcon(id: sp.id),
            ),
            MsSettingRow(
              title: a.name,
              description: a.nameHint,
              wideControl: true,
              control: SizedBox(
                width: PixelScope.of(context).d(400),
                child: MsTextInput(
                  controller: _name,
                  semanticLabel: a.name,
                  error: _error,
                  maxLength: 40,
                  onSubmitted: (_) => _rename(),
                  actions: [
                    MsButton(
                      label: a.rename,
                      loading: _busy,
                      onPressed: _busy || !changed ? null : _rename,
                    ),
                  ],
                ),
              ),
            ),
            MsSettingRow(
              title: a.profile,
              description: a.profileHint,
              control: MsText(s.world.profile(sp.profile), role: MsTextRole.label),
            ),
            MsSettingRow(
              title: a.idLabel,
              description: a.idHint,
              control: MsText(sp.id, role: MsTextRole.mono),
            ),
          ],
        ),
      ],
    );
  }
}
