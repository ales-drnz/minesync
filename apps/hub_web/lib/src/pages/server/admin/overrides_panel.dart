// Own or inherited values: autosave, shutdown, restarts, port test, retention,
// deletion protection.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../api/hub_api.dart';
import '../../../l10n/l10n.dart';
import '../../../widgets/feedback.dart';
import 'patch.dart';

/// A group of fields that are inherited or customized together.
enum _Group { autosave, autostop, crash, port, retention, protection }

class OverridesPanel extends StatefulWidget {
  const OverridesPanel({super.key, required this.details});
  final SpaceDetails details;

  @override
  State<OverridesPanel> createState() => _OverridesPanelState();
}

class _OverridesPanelState extends State<OverridesPanel> {
  final _custom = <_Group>{};
  final _c = <String, TextEditingController>{};
  late bool _autostop;
  late bool _portTest;
  final _errors = <String, String>{};
  bool _busy = false;

  SpaceDetails get det => widget.details;
  SpaceSettings get eff => det.settings ?? const SpaceSettings();
  SpaceSettings get inh => det.inherited ?? const SpaceSettings();

  Map<String, Object?> _ov(String section) =>
      (det.overrides[section] as Map<String, Object?>?) ?? const {};

  static const _fields = {
    _Group.autosave: ('sessions', ['autosaveMinutes']),
    _Group.autostop: ('sessions', ['autostop', 'autostopMinutes']),
    _Group.crash: ('sessions', ['crashRestarts']),
    _Group.port: ('sessions', ['portTest']),
    _Group.retention: ('history', ['keepLast', 'keepHours', 'keepDays']),
    _Group.protection: ('protection', ['massDeleteRatio', 'massDeleteMinFiles']),
  };

  @override
  void initState() {
    super.initState();
    for (final e in _fields.entries) {
      final ov = _ov(e.value.$1);
      if (e.value.$2.any(ov.containsKey)) _custom.add(e.key);
    }
    final ss = eff.sessions;
    final h = eff.history;
    final p = eff.protection;
    void ctl(String k, Object v) => _c[k] = TextEditingController(text: '$v');
    ctl('autosaveMinutes', ss.autosaveMinutes);
    ctl('autostopMinutes', ss.autostopMinutes);
    ctl('crashRestarts', ss.crashRestarts);
    ctl('keepLast', h.keepLast);
    ctl('keepHours', h.keepHours);
    ctl('keepDays', h.keepDays);
    ctl('massDeleteRatio', (p.massDeleteRatio * 100).round());
    ctl('massDeleteMinFiles', p.massDeleteMinFiles);
    _autostop = ss.autostop;
    _portTest = ss.portTest;
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  int? _int(String k) => int.tryParse(_c[k]!.text.trim());

  Future<void> _save() async {
    final a = context.s.server.admin;
    _errors.clear();
    final sections = <String, Map<String, Object?>>{
      'sessions': {},
      'history': {},
      'protection': {},
    };
    void put(String section, String k, Object? v) {
      if (v == null) {
        _errors[k] = a.notANumber;
      } else {
        sections[section]![k] = v;
      }
    }

    for (final g in _custom) {
      switch (g) {
        case _Group.autosave:
          put('sessions', 'autosaveMinutes', _int('autosaveMinutes'));
        case _Group.autostop:
          put('sessions', 'autostop', _autostop);
          if (_autostop) put('sessions', 'autostopMinutes', _int('autostopMinutes'));
        case _Group.crash:
          put('sessions', 'crashRestarts', _int('crashRestarts'));
        case _Group.port:
          put('sessions', 'portTest', _portTest);
        case _Group.retention:
          for (final k in ['keepLast', 'keepHours', 'keepDays']) {
            put('history', k, _int(k));
          }
        case _Group.protection:
          final pct = _int('massDeleteRatio');
          put('protection', 'massDeleteRatio', pct == null ? null : pct / 100);
          put('protection', 'massDeleteMinFiles', _int('massDeleteMinFiles'));
      }
    }
    if (_errors.isNotEmpty) {
      setState(() {});
      return;
    }
    setState(() => _busy = true);
    try {
      await patchServer(context, det.summary.id, SpacePatch(overrides: sections), a.overridesSaved);
    } on ApiError catch (e) {
      final field = e.details['field'];
      if (field is String && mounted) {
        setState(() => _errors[field.split('.').last] = errorText(context.s, e));
      }
    } on Object {
      // already notified
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _num(String k, {String? unit}) => MsTextInput(
    controller: _c[k],
    semanticLabel: context.s.server.admin.fieldLabel(k),
    width: 88,
    unit: unit,
    error: _errors[k],
    keyboardType: TextInputType.number,
  );

  Widget _switch(String label, {required bool value, required ValueChanged<bool> onChanged}) => Row(
    spacing: PixelScope.of(context).d(12),
    children: [
      MsSwitch(value: value, semanticLabel: label, onChanged: onChanged),
      Expanded(child: ExcludeSemantics(child: MsText(label))),
    ],
  );

  Widget _row(_Group grp, String label, String inherited, List<Widget> Function() custom) {
    final a = context.s.server.admin;
    final on = _custom.contains(grp);
    return MsSettingRow(
      title: label,
      description: on ? a.globalIs(inherited) : a.fromHub(inherited),
      wideControl: true,
      control: MsSegmented<bool>(
        semanticLabel: a.originOf(label),
        value: on,
        segments: [
          MsSegment(value: false, label: a.inherit),
          MsSegment(value: true, label: a.customize),
        ],
        onChanged: (v) => setState(() => v ? _custom.add(grp) : _custom.remove(grp)),
      ),
      below: on
          ? MsStack(gap: 8, crossAxisAlignment: CrossAxisAlignment.start, children: custom())
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final a = s.server.admin;
    final i = inh;
    return MsStack(
      gap: 0,
      children: [
        MsSectionHead(a.overridesTitle, text: a.overridesNote),
        MsList(
          children: [
            _row(
              _Group.autosave,
              a.autosave,
              a.minutes(i.sessions.autosaveMinutes),
              () => [_num('autosaveMinutes', unit: a.minutesUnit)],
            ),
            _row(
              _Group.autostop,
              a.autostop,
              i.sessions.autostop ? a.autostopOn(i.sessions.autostopMinutes) : a.off,
              () => [
                _switch(
                  a.autostopSwitch,
                  value: _autostop,
                  onChanged: (v) => setState(() => _autostop = v),
                ),
                if (_autostop) _num('autostopMinutes', unit: a.autostopUnit),
              ],
            ),
            _row(
              _Group.crash,
              a.crashRestarts,
              '${i.sessions.crashRestarts}',
              () => [_num('crashRestarts')],
            ),
            _row(
              _Group.port,
              a.portTest,
              i.sessions.portTest ? a.on : a.off,
              () => [
                _switch(
                  a.portTestSwitch,
                  value: _portTest,
                  onChanged: (v) => setState(() => _portTest = v),
                ),
              ],
            ),
            _row(
              _Group.retention,
              a.retention,
              a.retentionValue(i.history.keepLast, i.history.keepHours, i.history.keepDays),
              () => [
                _num('keepLast', unit: a.keepLastUnit),
                _num('keepHours', unit: a.keepHoursUnit),
                _num('keepDays', unit: a.keepDaysUnit),
              ],
            ),
            _row(
              _Group.protection,
              a.protection,
              a.protectionValue(
                (i.protection.massDeleteRatio * 100).round(),
                i.protection.massDeleteMinFiles,
              ),
              () => [
                _num('massDeleteRatio', unit: a.ratioUnit),
                _num('massDeleteMinFiles', unit: a.minFilesUnit),
              ],
            ),
          ],
        ),
        SizedBox(height: PixelScope.of(context).d(16)),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: MsButton(
            label: s.actions.save,
            variant: MsButtonVariant.primary,
            loading: _busy,
            onPressed: _busy ? null : _save,
          ),
        ),
      ],
    );
  }
}
