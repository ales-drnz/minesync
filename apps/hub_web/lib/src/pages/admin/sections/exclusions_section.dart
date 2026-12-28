// Default exclusions per profile (minecraft/generic, with how many servers use
// them): locked system patterns, add/remove, «Test a path» with `POST
// /exclusions/test` on the draft list.
import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../state/hub_state.dart';
import '../../../widgets/feedback.dart';
import '../admin_data.dart';
import '../widgets/setting_row.dart';

class ExclusionsSection extends StatefulWidget {
  const ExclusionsSection({super.key});

  @override
  State<ExclusionsSection> createState() => _ExclusionsSectionState();
}

class _ExclusionsSectionState extends State<ExclusionsSection> {
  var _profile = Profile.minecraft;
  final _add = TextEditingController();
  final _path = TextEditingController();
  String? _addError;
  ExclusionTest? _result;
  Object? _testError;
  bool _testing = false;

  @override
  void dispose() {
    _add.dispose();
    _path.dispose();
    super.dispose();
  }

  String get _field => _profile.name;

  List<String> _list(AdminData d) => List<String>.from(d.value('exclusions', _field)! as List);

  void _addPattern() {
    final d = AdminScope.read(context);
    final b = context.s.admin.bot;
    final p = _add.text.trim();
    if (p.isEmpty) return;
    final list = _list(d);
    if (list.contains(p) || systemExclusions.contains(p)) {
      setState(() => _addError = b.duplicate);
      return;
    }
    if (p.length > 256) {
      setState(() => _addError = b.tooLong);
      return;
    }
    setState(() => _addError = null);
    _add.clear();
    d.set('exclusions', _field, [...list, p]);
  }

  void _remove(String p) {
    final d = AdminScope.read(context);
    d.set('exclusions', _field, _list(d)..remove(p));
  }

  Future<void> _test() async {
    final path = _path.text.trim();
    if (path.isEmpty) return;
    final d = AdminScope.read(context);
    setState(() => _testing = true);
    try {
      final r = await d.app.api.testExclusion(path: path, profile: _profile, patterns: _list(d));
      if (mounted) {
        setState(() {
          _result = r;
          _testError = null;
        });
      }
    } on Object catch (e) {
      if (mounted) setState(() => _testError = e);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    final app = HubStateScope.of(context);
    final s = context.s;
    final b = s.admin.bot;
    int count(Profile p) => app.spaces.where((sp) => sp.profile == p).length;
    final list = _list(d);
    MsText small(String t) => MsText(t, role: MsTextRole.bodyS, tone: MsTextTone.secondary);
    final listPart = MsStack(
      children: [
        MsFieldNotes(
          label: b.profile,
          child: MsSegmented<Profile>(
            semanticLabel: b.profile,
            value: _profile,
            segments: [
              MsSegment(
                value: Profile.minecraft,
                label: b.profileCount(b.minecraft, count(Profile.minecraft)),
              ),
              MsSegment(
                value: Profile.generic,
                label: b.profileCount(b.generic, count(Profile.generic)),
              ),
            ],
            onChanged: (p) => setState(() {
              _profile = p;
              _result = null;
              _addError = null;
            }),
          ),
        ),
        MsList(
          dense: true,
          semanticLabel: b.exTitle,
          children: [
            for (final p in systemExclusions)
              MsListRow(
                title: p,
                mono: true,
                trailing: MsChip(b.system, icon: MsIcons.lock),
              ),
            for (final p in list)
              MsListRow(
                title: p,
                mono: true,
                trailing: MsButton.icon(
                  icon: MsIcons.x,
                  label: b.removePattern(p),
                  size: MsButtonSize.small,
                  onPressed: () => _remove(p),
                ),
              ),
          ],
        ),
        MsTextInput(
          controller: _add,
          label: b.newPattern,
          mono: true,
          placeholder: b.newPatternHint,
          error: _addError,
          onSubmitted: (_) => _addPattern(),
          actions: [MsButton(label: b.add, icon: MsIcons.plus, onPressed: _addPattern)],
        ),
        ?fieldFoot(
          context,
          section: 'exclusions',
          field: _field,
          text: (v) => '${(v! as List).length} pattern',
        ),
      ],
    );
    final r = _result;
    final testPart = MsStack(
      children: [
        MsTextInput(
          controller: _path,
          label: b.testTitle,
          help: b.testHint,
          error: _testError == null ? null : errorText(s, _testError!),
          mono: true,
          placeholder: b.testPlaceholder,
          onSubmitted: (_) => _test(),
          actions: [
            MsButton(
              label: b.testButton,
              icon: MsIcons.search,
              loading: _testing,
              onPressed: _testing ? null : _test,
            ),
          ],
        ),
        if (_testError == null && r != null)
          MsStack(
            gap: 4,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              r.excluded
                  ? MsStateMark(icon: MsIcons.filter, label: b.excluded, tone: MsTone.play)
                  : MsStateMark(icon: MsIcons.upload, label: b.goesToHub, tone: MsTone.free),
              MsText(r.path, role: MsTextRole.mono),
              if (r.excluded)
                MsWrap(
                  children: [
                    small(r.source == ExclusionSource.system ? b.bySystem : b.byRule),
                    if (r.pattern != null) MsText(r.pattern!, role: MsTextRole.mono),
                  ],
                ),
            ],
          ),
        small(b.exNote),
      ],
    );
    return MsStack(
      children: [
        MsWrap(
          gap: 16,
          children: [
            for (final (code, what) in b.exSyntax)
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: PixelScope.of(context).d(8),
                children: [
                  MsText(code, role: MsTextRole.mono),
                  Flexible(child: small(what)),
                ],
              ),
          ],
        ),
        MsColumns(minWidth: 300, children: [(3, listPart), (2, testPart)]),
      ],
    );
  }
}
