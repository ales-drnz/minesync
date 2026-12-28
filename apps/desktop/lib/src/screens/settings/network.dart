// Settings: downloads in advance and the bandwidth of the uploads.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../l10n/l10n.dart';
import '../../state/app_state.dart';

List<MsSettingRow> networkRows(BuildContext context, AppState app) {
  final t = context.s.settings;
  final fmt = context.s.fmt;
  final l = UploadLimit.fromPrefs(app.config.prefs);
  final measured = _measured(app);
  return [
    MsSettingRow(
      title: t.prefetch,
      description: t.prefetchHint,
      control: MsSwitch(
        value: app.config.prefs['prefetch'] != false,
        semanticLabel: t.prefetch,
        // on is the default: only off is saved
        onChanged: (v) => app.setPref('prefetch', v ? null : false),
      ),
    ),
    MsSettingRow(
      title: t.bandwidth,
      description: switch (l.mode) {
        UploadLimitMode.auto => t.bwAutoText(
          measured == null ? null : fmt.size(measured * UploadLimit.autoShare ~/ 100),
        ),
        UploadLimitMode.percent => t.bwPercentText,
        UploadLimitMode.fixed => t.bwFixedText,
        UploadLimitMode.none => t.bwNoneText,
      },
      wideControl: true,
      control: MsSegmented<UploadLimitMode>(
        semanticLabel: t.bandwidth,
        value: l.mode,
        onChanged: (m) => _setLimit(app, l.copyWith(mode: m)),
        segments: [
          MsSegment(value: UploadLimitMode.auto, label: t.bwAuto),
          MsSegment(value: UploadLimitMode.percent, label: t.bwPercent),
          MsSegment(value: UploadLimitMode.fixed, label: t.bwFixed),
          MsSegment(value: UploadLimitMode.none, label: t.bwNone),
        ],
      ),
      below: switch (l.mode) {
        UploadLimitMode.percent => Align(
          alignment: AlignmentDirectional.centerEnd,
          heightFactor: 1,
          child: SizedBox(
            width: PixelScope.of(context).d(280),
            child: Row(
              spacing: PixelScope.of(context).d(16),
              children: [
                MsText(fmt.percent(l.percent / 100), tone: MsTextTone.secondary),
                Expanded(
                  child: MsSlider(
                    value: l.percent.toDouble(),
                    min: 10,
                    max: 100,
                    step: 5,
                    semanticLabel: t.bwPercent,
                    semanticFormatter: (v) => fmt.percent(v / 100),
                    onChanged: (v) => _setLimit(app, l.copyWith(percent: v.round())),
                  ),
                ),
              ],
            ),
          ),
        ),
        UploadLimitMode.fixed => Align(
          alignment: AlignmentDirectional.centerEnd,
          heightFactor: 1,
          child: _SpeedField(app: app),
        ),
        _ => null,
      },
    ),
  ];
}

/// Upload speed measured by the session, or by the last one.
int? _measured(AppState app) =>
    app.session?.measuredUploadBps ?? (app.config.prefs[measuredUploadPref] as num?)?.toInt();

Future<void> _setLimit(AppState app, UploadLimit l) async {
  await app.setPref('uploadLimit', l.toJson());
  app.session?.setUploadLimit(l.bytesPerSecond(_measured(app)));
}

class _SpeedField extends StatefulWidget {
  const _SpeedField({required this.app});
  final AppState app;

  @override
  State<_SpeedField> createState() => _SpeedFieldState();
}

class _SpeedFieldState extends State<_SpeedField> {
  late final _kib = TextEditingController(text: '${_limit.kib}');

  UploadLimit get _limit => UploadLimit.fromPrefs(widget.app.config.prefs);

  @override
  void dispose() {
    _kib.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.s.settings;
    final n = int.tryParse(_kib.text) ?? 0;
    return MsTextInput(
      controller: _kib,
      width: 88,
      unit: t.kibUnit,
      semanticLabel: t.kibLabel,
      failed: n <= 0,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onChanged: (text) {
        setState(() {});
        final n = int.tryParse(text);
        if (n != null && n > 0) unawaited(_setLimit(widget.app, _limit.copyWith(kib: n)));
      },
    );
  }
}
