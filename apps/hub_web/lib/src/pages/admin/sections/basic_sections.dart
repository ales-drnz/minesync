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
    final name = (d.value('general', 'name') ?? '') as String;
    return MsList(
      children: [
        MsSettingRow(
          title: s.nameLabel,
          description: s.nameHint,
          below: MsStack(
            gap: 8,
            children: [
              TextSettingInput(
                section: 'general',
                field: 'name',
                maxLength: maxHubName,
                semanticLabel: s.nameLabel,
                validate: (v) => v.isEmpty ? s.nameRequired : null,
              ),
              ?fieldFoot(
                context,
                section: 'general',
                field: 'name',
                text: (v) => '$v',
                extra: s.nameCount(name.characters.length, maxHubName),
              ),
            ],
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

/// «N servers have their own values» notice with the link to their Administration
/// tab.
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
    if (own.isEmpty) return const SizedBox.shrink();
    final open = [
      for (final (sp, _) in own.take(3))
        MsButton(
          label: s.openServer(sp.name),
          onPressed: () => context.go(HubRoutes.server(sp.id, ServerTab.admin)),
        ),
    ];
    return MsAlert(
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
    final defStop = d.defaultOf('sessions', 'autostopMinutes')! as int;
    return MsStack(
      children: [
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
            SwitchSetting(
              section: 'sessions',
              field: 'autostop',
              label: s.autostop,
              hint: s.autostopHint,
              below: MsStack(
                gap: 8,
                children: [
                  MsWrap(
                    children: [
                      MsText(s.autostopAfter, tone: MsTextTone.secondary),
                      NumberInput(
                        section: 'sessions',
                        field: 'autostopMinutes',
                        enabled: stop,
                        semanticLabel: s.autostopUnit,
                        unit: s.autostopUnit,
                      ),
                    ],
                  ),
                  ?fieldFoot(
                    context,
                    section: 'sessions',
                    field: 'autostop',
                    text: (v) => onOff(context, v),
                    defaultText: s.autostopDefault(defStop),
                  ),
                  ?fieldFoot(
                    context,
                    section: 'sessions',
                    field: 'autostopMinutes',
                    text: (v) => s.minutes(v! as int),
                    defaultText: '',
                  ),
                ],
              ),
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
        OwnValuesAlert(section: 'sessions', describe: (f) => describeSessions(s, f)),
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
              role: MsTextRole.bodyS,
            )
          : MsText.rich([
              for (final (t, b) in s.example(
                ex.name,
                context.s.fmt.number(files),
                context.s.fmt.number(files * pct ~/ 100),
              ))
                MsSpan(t, strong: b),
            ], role: MsTextRole.bodyS);
    }
    return MsStack(
      children: [
        MsList(
          children: [
            MsSettingRow(
              title: s.ratio,
              description: s.ratioHint,
              below: MsStack(
                gap: 8,
                children: [
                  Row(
                    spacing: PixelScope.of(context).d(12),
                    children: [
                      Expanded(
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
                        unit: '%',
                      ),
                    ],
                  ),
                  ?example,
                  ?fieldFoot(
                    context,
                    section: 'protection',
                    field: 'massDeletePercent',
                    text: (v) => s.percent(v! as int),
                  ),
                ],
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
        OwnValuesAlert(
          section: 'protection',
          describe: (f) => f['massDeleteRatio'] is num
              ? s.ovProtection(((f['massDeleteRatio']! as num) * 100).round())
              : s.minFiles,
        ),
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
