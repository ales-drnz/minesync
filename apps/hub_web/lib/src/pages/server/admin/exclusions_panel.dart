// Own exclusions, with the inherited ones in view.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../api/hub_api.dart';
import '../../../l10n/l10n.dart';
import '../../../widgets/feedback.dart';
import 'patch.dart';

/// Patterns of the profile shown at first.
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
    Widget group(String title, List<Widget> chips) => MsStack(
      gap: 8,
      children: [
        MsText(title, role: MsTextRole.label),
        MsWrap(children: chips),
      ],
    );
    return MsStack(
      gap: 0,
      children: [
        MsSectionHead(a.exclusionsTitle),
        MsPane(
          child: MsStack(
            gap: 20,
            children: [
              if (d.ownExclusions.isNotEmpty)
                group(a.ownPatterns(d.summary.name), [
                  for (final p in d.ownExclusions)
                    MsChip.pattern(
                      p,
                      removeLabel: a.removePattern(p),
                      onRemove: () {
                        if (_busy) return;
                        _set([...d.ownExclusions.where((x) => x != p)], a.patternRemoved(p));
                      },
                    ),
                ]),
              MsTextInput(
                controller: _new,
                label: a.newPattern,
                error: _error,
                mono: true,
                placeholder: a.patternPlaceholder,
                onSubmitted: (_) => _add(),
                actions: [
                  MsButton(
                    label: a.add,
                    icon: MsIcons.plus,
                    loading: _busy,
                    onPressed: _busy ? null : _add,
                  ),
                ],
              ),
              if (profile.isNotEmpty)
                group(a.profilePatterns(context.s.world.profile(d.summary.profile)), [
                  for (final p in shownProfile) MsChip.pattern(p),
                  if (profile.length > shownProfile.length)
                    MsButton(
                      label: a.moreFromProfile(profile.length - shownProfile.length),
                      size: MsButtonSize.small,
                      onPressed: () => setState(() => _all = true),
                    ),
                ]),
              group(a.systemPatterns, [for (final p in systemExclusions) MsChip.pattern(p)]),
            ],
          ),
        ),
      ],
    );
  }
}
