// Own exclusions, with the inherited ones in view.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../api/hub_api.dart';
import '../../../l10n/l10n.dart';
import '../../../widgets/feedback.dart';
import 'patch.dart';

/// Profile rows shown before "altre N".
const _profilePreview = 6;

class ExclusionsPanel extends StatefulWidget {
  const ExclusionsPanel({required this.details});
  final SpaceDetails details;

  @override
  State<ExclusionsPanel> createState() => _ExclusionsPanelState();
}

class _ExclusionsPanelState extends State<ExclusionsPanel> {
  final _new = TextEditingController();
  bool _busy = false;
  bool _all = false;
  String? _error;

  @override
  void dispose() {
    _new.dispose();
    super.dispose();
  }

  Future<void> _set(List<String> list, String done) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await patchServer(context, widget.details.summary.id, SpacePatch(exclusions: list), done);
      _new.clear();
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorText(context.s, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _add() {
    final a = context.s.server.admin;
    final p = _new.text.trim();
    final own = widget.details.ownExclusions;
    if (p.isEmpty) return;
    if (own.contains(p)) {
      setState(() => _error = a.alreadyThere);
      return;
    }
    _set([...own, p], a.patternAdded(p));
  }

  @override
  Widget build(BuildContext context) {
    final a = context.s.server.admin;
    final d = widget.details;
    final profile = d.profileExclusions;
    final shownProfile = _all ? profile : profile.take(_profilePreview).toList();
    return MsStack(
      children: [
        MsSectionHead(a.exclusionsTitle),
        MsList(
          dense: true,
          children: [
            for (final p in systemExclusions)
              MsListRow(
                title: p,
                mono: true,
                trailing: MsChip(a.system, icon: MsIcons.lock),
              ),
            for (final p in shownProfile)
              MsListRow(title: p, mono: true, enabled: false, trailing: MsChip(a.fromProfile)),
            for (final p in d.ownExclusions)
              MsListRow(
                title: p,
                mono: true,
                trailing: MsButton.icon(
                  icon: MsIcons.x,
                  label: a.removePattern(p),
                  size: MsButtonSize.small,
                  onPressed: _busy
                      ? null
                      : () => _set([...d.ownExclusions.where((x) => x != p)], a.patternRemoved(p)),
                ),
              ),
          ],
        ),
        if (profile.length > shownProfile.length)
          Align(
            alignment: Alignment.centerLeft,
            child: MsButton(
              label: a.moreFromProfile(
                profile.length - shownProfile.length,
                context.s.world.profile(d.summary.profile),
              ),
              onPressed: () => setState(() => _all = true),
            ),
          ),
        MsTextInput(
          controller: _new,
          label: a.newPattern,
          error: _error,
          mono: true,
          placeholder: a.patternPlaceholder,
          onSubmitted: (_) => _add(),
          actions: [MsButton(label: a.add, loading: _busy, onPressed: _busy ? null : _add)],
        ),
        MsText(
          a.exclusionsNote(d.summary.name),
          role: MsTextRole.bodyS,
          tone: MsTextTone.secondary,
        ),
      ],
    );
  }
}
