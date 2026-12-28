// Default exclusions per profile (minecraft/generic, with how many servers use
// them): locked system patterns, add/remove, how a pattern is written, and what
// becomes of a path, asked with `POST /exclusions/test` while one types and
// again at every change of the patterns.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../state/hub_state.dart';
import '../../../state/retry_when_online.dart';
import '../../../widgets/feedback.dart';
import '../admin_data.dart';
import '../widgets/setting_row.dart';

class ExclusionsSection extends StatefulWidget {
  const ExclusionsSection({super.key});

  @override
  State<ExclusionsSection> createState() => _ExclusionsSectionState();
}

class _ExclusionsSectionState extends State<ExclusionsSection> with RetryWhenOnline {
  var _profile = Profile.minecraft;
  final _add = TextEditingController();
  final _path = TextEditingController();
  String? _addError;

  /// What the preview was last asked for.
  (String, Profile, List<String>)? _asked;
  Timer? _timer;
  ExclusionTest? _result;
  Object? _testError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    AdminScope.of(context);
    _preview();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _add.dispose();
    _path.dispose();
    super.dispose();
  }

  @override
  void retryFailed() => _asked = null;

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

  /// Asks again if the path, the profile or the patterns are not those of the
  /// last answer.
  void _preview() {
    final d = AdminScope.read(context);
    final ask = (_path.text.trim(), _profile, _list(d));
    final last = _asked;
    if (last != null && last.$1 == ask.$1 && last.$2 == ask.$2 && sameValue(last.$3, ask.$3)) {
      return;
    }
    _asked = ask;
    _timer?.cancel();
    if (ask.$1.isEmpty) {
      _result = null;
      _testError = null;
      return;
    }
    _timer = Timer(const Duration(milliseconds: 300), () async {
      ExclusionTest? result;
      Object? error;
      try {
        result = await d.app.api.testExclusion(path: ask.$1, profile: ask.$2, patterns: ask.$3);
      } on Object catch (e) {
        error = e;
      }
      if (!mounted || _asked != ask) return;
      if (error != null) failed = true;
      setState(() {
        _result = result;
        _testError = error;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    final app = HubStateScope.of(context);
    final b = context.s.admin.bot;
    int count(Profile p) => app.spaces.where((sp) => sp.profile == p).length;
    return MsStack(
      gap: 32,
      children: [
        MsStack(
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: MsSegmented<Profile>(
                semanticLabel: b.profile,
                value: _profile,
                segments: [
                  for (final (p, name) in [
                    (Profile.minecraft, b.minecraft),
                    (Profile.generic, b.generic),
                  ])
                    MsSegment(value: p, label: name, count: '${count(p)}'),
                ],
                onChanged: (p) => setState(() {
                  _profile = p;
                  _addError = null;
                  _preview();
                }),
              ),
            ),
            MsPane(
              child: MsStack(
                children: [
                  Semantics(
                    container: true,
                    explicitChildNodes: true,
                    label: b.exTitle,
                    child: MsWrap(
                      children: [
                        for (final p in systemExclusions) MsChip.pattern(p),
                        for (final p in _list(d))
                          MsChip.pattern(
                            p,
                            removeLabel: b.removePattern(p),
                            onRemove: () => _remove(p),
                          ),
                      ],
                    ),
                  ),
                  MsFieldNotes(
                    error: _addError,
                    child: MsSplitRow(
                      gap: 8,
                      runGap: 8,
                      start: MsTextInput(
                        controller: _add,
                        semanticLabel: b.newPattern,
                        placeholder: b.newPatternHint,
                        failed: _addError != null,
                        onSubmitted: (_) => _addPattern(),
                      ),
                      end: MsButton(label: b.add, icon: MsIcons.plus, onPressed: _addPattern),
                    ),
                  ),
                  ?fieldFoot(
                    context,
                    section: 'exclusions',
                    field: _field,
                    text: (v) => b.patterns((v! as List).length),
                  ),
                  MsText(b.exNote, role: MsTextRole.bodyS, tone: MsTextTone.secondary),
                ],
              ),
            ),
          ],
        ),
        MsStack(
          children: [
            MsSectionHead(b.howTitle),
            MsList(
              dense: true,
              children: [
                for (final (code, what) in b.exSyntax)
                  MsRowBox(
                    child: Row(
                      spacing: PixelScope.of(context).d(16),
                      children: [
                        SizedBox(
                          width: PixelScope.of(
                            context,
                          ).d(MediaQuery.textScalerOf(context).scale(80)),
                          child: MsText(code, role: MsTextRole.mono),
                        ),
                        Expanded(child: MsText(what, role: MsTextRole.label)),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
        MsStack(
          children: [
            MsSectionHead(b.testTitle),
            MsPane(
              child: MsStack(
                children: [
                  MsTextInput(
                    controller: _path,
                    semanticLabel: b.testTitle,
                    placeholder: b.testPlaceholder,
                    error: _testError == null ? null : errorText(context.s, _testError!),
                    onChanged: (_) => setState(_preview),
                  ),
                  if (_result case final r?) _outcome(context, r),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _outcome(BuildContext context, ExclusionTest r) {
    final b = context.s.admin.bot;
    return Semantics(
      liveRegion: true,
      container: true,
      child: MsWrap(
        children: [
          r.excluded
              ? MsStateMark(icon: MsIcons.filter, label: b.excluded, tone: MsTone.play)
              : MsStateMark(icon: MsIcons.upload, label: b.goesToHub, tone: MsTone.free),
          if (r.excluded) ...[
            MsText(r.source == ExclusionSource.system ? b.bySystem : b.byRule),
            if (r.pattern != null) MsText(r.pattern!, role: MsTextRole.mono),
          ],
        ],
      ),
    );
  }
}
