// Simple Admin sections: General (name and language), Play sessions (default
// values, servers with own values), Protections (threshold with the example on
// a real server), Statistics.
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../../l10n/l10n.dart';
import '../../../router.dart';
import '../../../state/hub_state.dart';
import '../admin_data.dart';
import '../widgets/setting_inputs.dart';
import '../widgets/setting_row.dart';

class GeneralSection extends StatelessWidget {
  const GeneralSection({super.key});

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    final s = context.s.admin;
    final name = d.typed('general', 'name') ?? (d.value('general', 'name') ?? '') as String;
    return MsList(
      children: [
        MsSettingRow(
          title: s.nameLabel,
          description: s.nameHint,
          control: TextSettingInput(
            section: 'general',
            field: 'name',
            maxLength: maxHubName,
            semanticLabel: s.nameLabel,
            validate: (v) => v.isEmpty ? s.nameRequired : null,
          ),
          below: fieldFoot(
            context,
            section: 'general',
            field: 'name',
            text: (v) => '$v',
            extra: s.nameCount(name.characters.length, maxHubName),
          ),
        ),
        ChoiceSetting(
          section: 'general',
          field: 'language',
          label: s.langLabel,
          hint: s.langHint,
          options: [('auto', s.langAuto), ('it', s.langIt), ('en', s.langEn)],
        ),
      ],
    );
  }
}

/// «N servers have their own values» notice with the link to their Admin tab.
class OwnValuesAlert extends StatelessWidget {
  const OwnValuesAlert({super.key, required this.section, required this.describe});

  final String section;

  /// Description of a server's overridden fields.
  final String Function(Map<String, Object?> fields) describe;

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    final s = context.s.admin;
    final own = d.overriding(section);
    final open = [
      for (final (sp, _) in own.take(3))
        MsButton(
          label: s.openServer(sp.name),
          onPressed: () => context.go(HubRoutes.server(sp.id, ServerTab.admin)),
        ),
    ];
    return MsAlert(
      tone: MsTone.play,
      title: s.ownValues(own.length),
      text: s.ownValuesText([for (final (sp, f) in own) '${sp.name}: ${describe(f)}'].join('; ')),
      // a notice has room for two buttons beside its text
      actions: open.length > 2 ? const [] : open,
      body: open.length > 2 ? MsWrap(children: open) : null,
    );
  }
}

String describeSessions(AdminStrings s, Map<String, Object?> f) => [
  if (f['autosaveMinutes'] case final int m) s.ovAutosave(m),
  if (f['autostop'] == false) s.ovAutostopOff,
  if (f['autostop'] != false && f['autostopMinutes'] is int)
    s.ovAutostop(f['autostopMinutes']! as int),
  if (f['crashRestarts'] case final int n) s.ovCrash(n),
  if (f['portTest'] case final bool on) s.ovPort(on),
].join(', ');

class SessionsSection extends StatelessWidget {
  const SessionsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    final s = context.s.admin;
    final stop = d.value('sessions', 'autostop') == true;
    return MsStack(
      children: [
        if (d.overriding('sessions').isNotEmpty)
          OwnValuesAlert(section: 'sessions', describe: (f) => describeSessions(s, f)),
        MsList(
          children: [
            NumberSetting(
              section: 'sessions',
              field: 'autosaveMinutes',
              label: s.autosave,
              hint: s.autosaveHint,
              unit: s.unitMinutes,
              text: (v) => s.minutes(v! as int),
            ),
            MsSettingRow(
              title: s.autostop,
              description: s.autostopHint,
              wideControl: true,
              control: MsWrap(
                gap: 16,
                children: [
                  NumberInput(
                    section: 'sessions',
                    field: 'autostopMinutes',
                    enabled: stop,
                    semanticLabel: s.autostopUnit,
                    unit: s.autostopUnit,
                  ),
                  MsSwitch(
                    value: stop,
                    semanticLabel: s.autostop,
                    onChanged: (v) {
                      d.set('sessions', 'autostop', v);
                      // its box is off: nobody could correct it
                      if (!v) d.dropTyped('sessions', 'autostopMinutes');
                    },
                  ),
                ],
              ),
              below: feet([
                fieldFoot(
                  context,
                  section: 'sessions',
                  field: 'autostop',
                  text: (v) => onOff(context, v),
                ),
                fieldFoot(
                  context,
                  section: 'sessions',
                  field: 'autostopMinutes',
                  text: (v) => s.minutes(v! as int),
                ),
              ]),
            ),
            NumberSetting(
              section: 'sessions',
              field: 'crashRestarts',
              label: s.crash,
              hint: s.crashHint,
              unit: s.unitAttempts,
              text: (v) => '$v',
            ),
            SwitchSetting(
              section: 'sessions',
              field: 'portTest',
              label: s.portTest,
              hint: s.portTestHint,
            ),
          ],
        ),
      ],
    );
  }
}

/// The server to use for the example: the one with the most files in the HEAD.
SpaceSummary? exampleSpace(List<SpaceSummary> spaces) {
  SpaceSummary? best;
  for (final sp in spaces) {
    final f = sp.head?.stats.files ?? 0;
    if (f > (best?.head?.stats.files ?? 0)) best = sp;
  }
  return best;
}

class ProtectionSection extends StatelessWidget {
  const ProtectionSection({super.key});

  @override
  Widget build(BuildContext context) {
    final d = AdminScope.of(context);
    final s = context.s.admin;
    final app = HubStateScope.of(context);
    final pct = d.value('protection', 'massDeletePercent')! as int;
    final minFiles = d.value('protection', 'massDeleteMinFiles')! as int;
    final ex = exampleSpace(app.spaces);
    Widget? example;
    if (ex != null) {
      final files = ex.head!.stats.files;
      example = files < minFiles
          ? MsText(
              s.exampleSmall(ex.name, context.s.fmt.number(files), context.s.fmt.number(minFiles)),
              tone: MsTextTone.secondary,
            )
          : MsText.rich([
              for (final (t, b) in s.example(
                ex.name,
                context.s.fmt.number(files),
                context.s.fmt.number(files * pct ~/ 100),
              ))
                MsSpan(t, strong: b),
            ]);
    }
    return MsStack(
      children: [
        if (d.overriding('protection').isNotEmpty)
          OwnValuesAlert(
            section: 'protection',
            describe: (f) => f['massDeleteRatio'] is num
                ? s.ovProtection(((f['massDeleteRatio']! as num) * 100).round())
                : s.minFiles,
          ),
        MsList(
          children: [
            MsSettingRow(
              title: s.ratio,
              description: s.ratioHint,
              wideControl: true,
              control: MsWrap(
                gap: 16,
                children: [
                  SizedBox(
                    width: PixelScope.of(context).d(240),
                    child: MsSlider(
                      value: pct.clamp(1, 100).toDouble(),
                      min: 1,
                      max: 100,
                      step: 1,
                      semanticLabel: s.ratioSlider,
                      semanticFormatter: (v) => s.percent(v.round()),
                      onChanged: (v) => d.set('protection', 'massDeletePercent', v.round()),
                    ),
                  ),
                  NumberInput(
                    section: 'protection',
                    field: 'massDeletePercent',
                    semanticLabel: s.ratio,
                    unit: s.unitPercentFiles,
                  ),
                ],
              ),
              below: fieldFoot(
                context,
                section: 'protection',
                field: 'massDeletePercent',
                text: (v) => s.percent(v! as int),
              ),
            ),
            NumberSetting(
              section: 'protection',
              field: 'massDeleteMinFiles',
              label: s.minFiles,
              hint: s.minFilesHint,
              unit: s.unitFiles,
              text: (v) => context.s.fmt.number(v! as int),
            ),
          ],
        ),
        ?example,
      ],
    );
  }
}

class StatsSection extends StatelessWidget {
  const StatsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.s.admin;
    return MsList(
      children: [
        NumberSetting(
          section: 'stats',
          field: 'sessionsKept',
          label: s.statsKept,
          hint: s.statsKeptHint,
          unit: s.unitSessions,
          text: (v) => '$v',
        ),
      ],
    );
  }
}
