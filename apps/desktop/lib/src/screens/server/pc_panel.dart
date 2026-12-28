// The server's copy on this PC: folder, version, disk and transfers.

import 'package:flutter/widgets.dart';
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

import '../../dialogs/java_dialog.dart';
import '../../dialogs/server_settings_dialog.dart';
import '../../l10n/l10n.dart';
import '../../state/app_state.dart';
import '../../state/space_state.dart';
import '../common.dart';

/// This server on this PC: local copy, folder, Java, memory and automatic
/// shutdown (preferences of this PC).
class PcPanel extends StatelessWidget {
  const PcPanel({required this.space, required this.state});
  final SpaceSummary space;
  final SpaceState state;

  @override
  Widget build(BuildContext context) {
    final app = AppStateScope.of(context);
    final strings = context.s;
    final s = strings.server;
    final t = strings.settings;
    final ss = state;
    final id = space.id;
    final mc = space.profile == Profile.minecraft;
    final head = space.headN;
    final base = ss.baseN;
    final pending = ss.pending;
    final java = ss.java;
    final prefs = ServerPrefs.fromPrefs(app.config.prefs, id);
    // without a choice on this PC the hub's one for the server applies
    // (read by _load, never during build)
    final hub = app.sessionSettings(id);
    final xmxGb = ((prefs.xmxMiB ?? 6144) / 1024).round().clamp(2, 16);
    final pill = !ss.linked
        ? null
        : pending != null
        ? MsPill(s.toDownload(pending.files), tone: MsStatusTone.warn)
        : ss.upToDate
        ? MsPill(s.upToDate, tone: MsStatusTone.ok)
        : null;
    final l = ss.layout;
    Widget change(String label, VoidCallback on) => MsButton(
      label: s.change,
      size: MsButtonSize.sm,
      semanticLabel: '${s.change} $label',
      onPressed: on,
    );
    return MsPanel(
      title: s.onPc,
      actions: [?pill],
      child: MsStack(
        gap: 12,
        children: [
          // rows like in the settings: icon, title with value and explanation
          // below, control on the right
          MsSettingList(
            children: [
              MsSettingRow(
                icon: const MsIcon(MsIcons.folder),
                tone: MsTextTone.info,
                title: s.folder,
                description: ss.linked
                    ? (base == null && head == 0
                          ? s.copyNever
                          : (base ?? 0) < head
                          ? s.copyBehind(base ?? 0, head)
                          : null)
                    : s.folderLater,
                // the path wraps instead of ending with dots
                value: MsText.mono(app.displayPath(ss.folder ?? ss.suggestedFolder), weight: 500),
                control: change(s.folder, () => showServerSettingsDialog(context, ss)),
              ),
              if (mc) ...[
                MsSettingRow(
                  icon: const MsIcon(MsIcons.java),
                  tone: MsTextTone.warn,
                  title: s.java,
                  description: prefs.javaPath == null ? t.javaAuto : null,
                  value: MsText(
                    java == null
                        ? (ss.javaLoading || ss.javas == null ? s.javaSearching : s.javaNone)
                        : s.javaOption(java.major),
                  ),
                  control: change(s.java, () => showJavaDialog(context, ss)),
                ),
                // a single row: the switch turns on the bar beside it
                // (which stays visible, off, at its value)
                MsSettingRow(
                  icon: const MsIcon(MsIcons.chart),
                  tone: MsTextTone.warn,
                  title: t.memoryMax,
                  description: t.memoryHint,
                  value: MsText(t.gb(xmxGb), tabular: true),
                  control: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: PixelScope.of(context).d(220),
                        child: MsSlider(
                          value: xmxGb.toDouble(),
                          min: 2,
                          max: 16,
                          step: 1,
                          semanticLabel: t.memoryMax,
                          semanticFormatter: (v) => t.gb(v.round()),
                          onChanged: prefs.xmxMiB == null
                              ? null
                              : (v) => app.setServerPref(id, 'xmx', v.round() * 1024),
                        ),
                      ),
                      SizedBox(width: PixelScope.of(context).d(16)),
                      MsSwitch(
                        value: prefs.xmxMiB != null,
                        semanticLabel: t.memorySet,
                        onChanged: (v) => app.setServerPref(id, 'xmx', v ? xmxGb * 1024 : null),
                      ),
                    ],
                  ),
                ),
                MsSettingRow(
                  icon: const MsIcon(MsIcons.stop),
                  tone: MsTextTone.warn,
                  title: t.autostop,
                  description: t.autostopHint(hub.autostopMinutes),
                  control: MsSwitch(
                    value: prefs.autostop ?? hub.autostop,
                    semanticLabel: t.autostop,
                    onChanged: (v) => app.setServerPref(id, 'autostop', v),
                  ),
                ),
              ],
            ],
          ),
          if (mc && l != null && !l.empty && l.launch == null)
            MsAlert(tone: MsAlertTone.warn, title: s.launchMissing),
          if (mc && ss.javaTooOld)
            MsAlert(
              tone: MsAlertTone.warn,
              title: s.javaOldTitle(java!.major),
              text: s.javaOldText(ss.requiredJava, ss.betterJava?.major),
              actions: [
                if (ss.betterJava != null)
                  MsButton(
                    label: s.useJava(ss.betterJava!.major),
                    size: MsButtonSize.sm,
                    onPressed: () => ss.useJava(ss.betterJava),
                  ),
              ],
            )
          else if (mc && ss.javas != null && java == null && ss.requiredJava > 0)
            MsAlert(
              tone: MsAlertTone.warn,
              title: s.javaNoneTitle(ss.requiredJava),
              text: s.javaNoneText(ss.requiredJava),
            ),
        ],
      ),
    );
  }
}

class TransferPanel extends StatelessWidget {
  const TransferPanel({required this.space, required this.state});
  final SpaceSummary space;
  final SpaceState state;

  @override
  Widget build(BuildContext context) {
    final strings = context.s;
    final s = strings.server;
    final f = strings.fmt;
    final t = state.transfer!;
    final op = SyncOpName.values[t.op.index];
    final frac = t.fraction;
    final eta = t.eta;
    return MsPanel(
      title: s.transfer,
      actions: [
        if (t.background) MsText.small(s.inBackground, tone: MsTextTone.secondary),
        MsButton(
          label: strings.actions.cancel,
          variant: MsButtonVariant.ghost,
          size: MsButtonSize.sm,
          onPressed: state.cancel,
        ),
      ],
      child: MsStack(
        gap: 12,
        children: [
          MsProgressMeta(
            start: RichLine([
              (s.transferTitle(t.phase, op, t.target), true),
              if (t.totalFiles > 0) (' (${s.filesOf(t.files, t.totalFiles)})', false),
            ], kind: MsTextKind.small),
            end: frac == null ? null : MsText.small(f.percent(frac), weight: 700, tabular: true),
          ),
          if (frac == null)
            MsProgress.indeterminate(semanticLabel: s.transferLabel(space.name))
          else
            MsProgress(value: frac, semanticLabel: s.transferLabel(space.name)),
          if (t.total > 0)
            MsProgressMeta(
              start: MsText.small(
                s.bytesOf(
                  f.size(t.done),
                  f.size(t.total),
                  t.bytesPerSecond == null ? null : f.speed(t.bytesPerSecond!),
                ),
                tabular: true,
              ),
              end: eta == null ? null : MsText.small(s.eta(f.timeLeft(eta)), tabular: true),
            ),
        ],
      ),
    );
  }
}
