// Name and profile of the server.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../api/hub_api.dart';
import '../../../l10n/l10n.dart';
import '../../../shell/feedback.dart';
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
    return MsPanel(
      title: a.identityTitle,
      child: MsStack(
        gap: 16,
        children: [
          MsField(
            label: a.name,
            help: a.nameHint,
            error: _error,
            child: MsInputGroup(
              input: MsTextInput(
                controller: _name,
                maxLength: 40,
                error: _error != null,
                semanticLabel: a.name,
                onSubmitted: (_) => _rename(),
              ),
              actions: [
                MsButton(
                  label: a.rename,
                  loading: _busy,
                  onPressed: _busy || !changed ? null : _rename,
                ),
              ],
            ),
          ),
          // identifier and profile: label/value rows as in the app
          MsKeyList(
            children: [
              MsKeyRow(
                label: a.idLabel,
                child: MsRow(
                  gap: 8,
                  children: [
                    MsCode(sp.id),
                    if (sp.dnsName != null)
                      MsText.small('(${sp.dnsName})', tone: MsTextTone.secondary),
                  ],
                ),
              ),
              MsKeyRow(
                label: a.profile,
                hint: a.profileHint,
                child: MsRow(
                  gap: 8,
                  children: [
                    MsText(context.s.world.profile(sp.profile)),
                    MsChip(a.readOnly, icon: const MsIcon(MsIcons.lock)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
